# CareLink: patient–doctor messaging on Amazon EKS

CareLink is a real-time messaging app for healthcare. Patients send messages and photos to their doctors, and doctors reply to patients or ask colleagues for advice.

The repository also holds the AWS platform the app runs on. Patient data is encrypted with a customer-managed KMS key. Each time someone opens or sends a message, the backend writes an audit record, and the records are kept for 6 years. The patient database is backed up every night, and AWS WAF and GuardDuty watch the traffic. Git holds no passwords, AWS keys or account IDs.

Terraform creates the infrastructure. GitHub Actions builds and scans the container images, and Argo CD deploys them from Git.

![Terraform](https://img.shields.io/badge/Terraform-7B42BC?style=for-the-badge&logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-232F3E?style=for-the-badge&logo=amazonwebservices&logoColor=white)
![Kubernetes](https://img.shields.io/badge/EKS-326CE5?style=for-the-badge&logo=kubernetes&logoColor=white)
![Argo CD](https://img.shields.io/badge/Argo%20CD-EF7B4D?style=for-the-badge&logo=argo&logoColor=white)
![Helm](https://img.shields.io/badge/Helm-0F1689?style=for-the-badge&logo=helm&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub%20Actions-2088FF?style=for-the-badge&logo=githubactions&logoColor=white)
![Trivy](https://img.shields.io/badge/Trivy-1904DA?style=for-the-badge)
![Prometheus](https://img.shields.io/badge/Prometheus-E6522C?style=for-the-badge&logo=prometheus&logoColor=white)
![HIPAA aligned](https://img.shields.io/badge/HIPAA-aligned-2E7D32?style=for-the-badge)

> The project covers the technical safeguards of the HIPAA Security Rule. A real deployment would also need a signed AWS Business Associate Addendum, HTTPS on its own domain, written policies and staff training. [docs/COMPLIANCE.md](docs/COMPLIANCE.md) maps each safeguard to the code. Use test data only.

---

## Contents

- [Screenshots](#screenshots)
- [Architecture](#architecture)
- [Features](#features)
- [Tech stack](#tech-stack)
- [Repository layout](#repository-layout)
- [What you must change to deploy it yourself](#what-you-must-change-to-deploy-it-yourself)
- [Step-by-step deployment](#step-by-step-deployment)
- [Destroying everything](#destroying-everything)

---

## Screenshots

| Patient view: only doctors are listed | Doctor view: patients and colleagues |
|---|---|
| ![Patient view](docs/images/patient-view.png) | ![Doctor view](docs/images/doctor-view.png) |

HTML typed into a message is displayed as text and never runs:

![Message with HTML shown as plain text](docs/images/chat-xss-escaped.png)

Argo CD with all 6 applications synced and healthy:

![Argo CD applications](docs/images/argocd.png)

Grafana showing the cluster (3 nodes, 46 pods):

![Grafana dashboard](docs/images/grafana.png)

---

## Architecture

```mermaid
flowchart LR
    dev([Developer]) -- git push --> gh[GitHub repo]

    subgraph cicd [GitHub Actions]
        ci[CI on pull requests<br/>build · Trivy image, secret and IaC scans<br/>terraform fmt/validate · helm lint]
        cd[CD on main<br/>build · Trivy scan · push<br/>commit new image tags]
    end
    gh --> ci
    gh --> cd
    cd -- OIDC, no stored keys --> ecr[(Amazon ECR<br/>KMS)]
    cd -- updates image tags --> gh

    users([Patients & doctors]) --> waf[AWS WAF]

    subgraph AWS [AWS ap-south-1]
        waf --> alb[Application Load Balancer]
        subgraph VPC [VPC · 3 AZs · flow logs]
            subgraph EKS [Amazon EKS · Secrets encrypted with KMS]
                argo[Argo CD]
                fe[Frontend<br/>React + nginx]
                be[Backend<br/>Node.js + Socket.io<br/>roles · audit log]
                db[(MongoDB<br/>EBS gp3 · KMS)]
                fb[Fluent Bit]
                eso[External Secrets]
                mon[Prometheus + Grafana]
            end
        end
        s3[(S3 PHI bucket<br/>KMS · private)]
        sm[(Secrets Manager<br/>KMS)]
        cw[(CloudWatch Logs<br/>audit trail · 6 years)]
        trail[CloudTrail]
        bk[AWS Backup<br/>daily]
        gd[GuardDuty]
    end

    alb -- / --> fe
    alb -- /api, /socket.io --> be
    be --> db
    be -- Pod Identity --> s3
    eso -- Pod Identity --> sm
    fb --> cw
    bk -. snapshots .-> db
    argo -- watches Git --> gh
```

### How a code change reaches production

1. A change to `backend/` or `frontend/` lands on `main`.
2. The CD workflow logs in to AWS with a short-lived GitHub OIDC token. It builds both images and scans them with Trivy, and stops if it finds a CRITICAL vulnerability. Then it pushes the images to ECR, tagged with the commit SHA.
3. CD writes the new image tags to `helm/carelink/values.yaml` and commits them. If a newer change is already on `main`, it skips the commit; if someone pushes at the same moment, it rebases and tries again.
4. Argo CD notices the commit and replaces the pods one by one, so the app stays up. To roll back, revert the commit.

Terraform gives Argo CD the ECR repository addresses inside AWS. Those addresses contain the AWS account ID, so this keeps the ID out of Git.

---

## Features

### Healthcare app

| Feature | Details |
|---|---|
| Patient and doctor roles | Patients can only see and message doctors. The server checks this on every request. |
| Doctor sign-up | Registering as a doctor needs a clinic invite code, which is kept in AWS Secrets Manager. |
| Audit trail | Logins, logouts, opened conversations, sent messages and refused requests are logged as JSON with the user, the other person, the time, the IP address and the result. Message text is not logged. |
| Automatic logoff | Sessions end after 30 minutes. The limit is set in `values.yaml`. |
| Photo storage | Images go to a private S3 bucket encrypted with KMS. The browser receives links that expire after 15 minutes. |
| WebSocket login | Socket.io checks the session cookie. The original app trusted a user ID sent by the browser, which let anyone read other people's messages. |
| Rate limits | Login and sign-up are rate-limited in the app, and WAF limits requests per IP. |

### Platform

| Area | Tools |
|---|---|
| Infrastructure as code | Terraform with the community VPC, EKS and Pod Identity modules; state in S3 with native locking |
| Kubernetes | EKS 1.36, a managed Spot node group on AL2023, VPC CNI with network policies, EBS CSI, metrics-server |
| GitOps | Argo CD "app of apps" with auto-sync, self-heal and prune |
| CI/CD | GitHub Actions, OIDC login to AWS, Trivy scans of images, secrets and IaC, actions pinned to commit SHAs, Dependabot |
| Secrets | AWS Secrets Manager, External Secrets Operator and EKS Pod Identity, with no access keys |
| Security | KMS, CloudTrail with S3 data events, VPC flow logs, AWS WAF, GuardDuty, non-root containers, default-deny network policies |
| Observability | Prometheus, Grafana and Alertmanager; app and audit logs sent to CloudWatch by Fluent Bit |
| Resilience | Horizontal pod autoscaler, pod disruption budget, pods spread across zones, health probes, nightly AWS Backup |

---

## Tech stack

App: React (Vite, Tailwind, DaisyUI, Zustand), Node.js 22 (Express, Socket.io, Mongoose 9), MongoDB 7, nginx on Alpine running as a non-root user.

Platform: AWS (VPC, EKS, ECR, S3, KMS, Secrets Manager, WAF, CloudTrail, GuardDuty, Backup, CloudWatch), Terraform, Helm, Argo CD, GitHub Actions, Trivy, External Secrets, Fluent Bit, Prometheus, Grafana.

---

## Repository layout

```
.
├── backend/                 Node.js API: roles, audit log, S3 storage, session timeout
├── frontend/                React app, served by Alpine nginx as a non-root user (uid 10101)
├── infra/
│   ├── bootstrap/           S3 bucket for Terraform state (run once)
│   └── terraform/           VPC, EKS, ECR, OIDC, KMS, S3, Secrets, WAF, CloudTrail, GuardDuty, Backup, Argo CD
├── helm/carelink/           Helm chart for the app
├── gitops/
│   ├── apps/                Argo CD apps: monitoring, external-secrets, platform
│   └── platform/            ClusterSecretStore (AWS Secrets Manager)
├── .github/workflows/       ci.yml (pull requests), cd.yml (deploy on main)
├── scripts/                 get-urls.sh, destroy.sh (bash / Git Bash)
└── docs/                    COMPLIANCE.md, LOCAL-DEVELOPMENT.md, images/
```

---

## What you must change to deploy it yourself

If you fork or clone this repo, these are the only places you need to edit.

### Files in the repo

| # | File | What to change |
|---|---|---|
| 1 | `infra/terraform/terraform.tfvars` (copy of `terraform.tfvars.example`, git-ignored) | `github_repo`: your `owner/repo`<br/>`gitops_repo_url`: your repo URL<br/>`api_allowed_cidrs`: your public IP followed by `/32`<br/>`alert_email`: your email<br/>`region`: only if you don't use `ap-south-1` |
| 2 | `infra/terraform/backend.hcl` (copy of `backend.hcl.example`, git-ignored) | `bucket`: the bucket name printed by `infra/bootstrap` |
| 3 | `infra/terraform/github-oidc.tf` | The `sub` value in the trust policy: your GitHub owner, owner ID, repo and repo ID (see below) |
| 4 | `gitops/apps/platform.yaml` | `repoURL`: your repo URL |
| 5 | `gitops/platform/cluster-secret-store.yaml` | `region`: only if you don't use `ap-south-1` |
| 6 | `helm/carelink/values.yaml` | Optional: `ingress.host` and `ingress.certificateArn` for HTTPS on your own domain |

#### The GitHub OIDC `sub` (item 3)

GitHub's OIDC token now includes numeric IDs:

```
repo:<OWNER>@<OWNER_ID>/<REPO>@<REPO_ID>:ref:refs/heads/main
```

You can look up both IDs without logging in if the repo is public:

```bash
curl -s https://api.github.com/users/<OWNER>        | grep '"id"' | head -1   # OWNER_ID
curl -s https://api.github.com/repos/<OWNER>/<REPO> | grep '"id"' | head -1   # REPO_ID
```

```powershell
(Invoke-RestMethod https://api.github.com/users/<OWNER>).id
(Invoke-RestMethod https://api.github.com/repos/<OWNER>/<REPO>).id
```

Then edit this line in `infra/terraform/github-oidc.tf`:

```hcl
values   = ["repo:<OWNER>@<OWNER_ID>/<REPO>@<REPO_ID>:ref:refs/heads/main"]
```

If the CD login still fails with "Not authorized to perform sts:AssumeRoleWithWebIdentity", CloudTrail records the exact `sub` that GitHub sent:

```powershell
(aws cloudtrail lookup-events --region ap-south-1 --lookup-attributes AttributeKey=EventName,AttributeValue=AssumeRoleWithWebIdentity --max-results 3 --output json | ConvertFrom-Json).Events |
  ForEach-Object { ($_.CloudTrailEvent | ConvertFrom-Json).userIdentity.userName }
```

Keep the project name `carelink`. The ECR repository names, the Helm chart path, the Kubernetes namespace and the workflows all use it, so renaming it means changing it in each of those places.

### Settings on GitHub

| Where | What |
|---|---|
| Settings → General → Danger Zone | Make the repo public. Argo CD reads it without logging in. For a private repo, give Argo CD a read-only token instead. |
| Settings → Secrets and variables → Actions → Variables | `AWS_REGION` = `ap-south-1`<br/>`AWS_ROLE_ARN` = the output of `terraform output -raw github_actions_role_arn` |
| Settings → Actions → General → Workflow permissions | Read and write, so CD can commit image tags |
| Settings → Rules → Rulesets (recommended) | Protect `main` with "Restrict deletions" and "Block force pushes". Don't require pull requests or status checks on `main`, because that would block the CD bot's tag commits. |

---

## Step-by-step deployment

The commands below are for PowerShell on Windows. On macOS or Linux, use `export` instead of `$env:`.

### Prerequisites

- An AWS account and an IAM user (for example `carelink-admin`) with AdministratorAccess and a CLI access key. Don't use the root account's keys.
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html), [Terraform](https://developer.hashicorp.com/terraform/install) 1.11 or newer, [kubectl](https://kubernetes.io/docs/tasks/tools/) and Git.
- A working folder outside OneDrive or Dropbox, such as `C:\projects\CareLink`. File syncing can corrupt Terraform's files and would upload your settings.

```powershell
aws configure --profile carelink        # access key, secret, region ap-south-1, json
$env:AWS_PROFILE = "carelink"           # run this in every new PowerShell window
aws sts get-caller-identity
```

### 1. Terraform state bucket (once)

```powershell
cd infra\bootstrap
terraform init
terraform apply                          # prints state_bucket = "carelink-tfstate-..."
```

`infra\bootstrap\terraform.tfstate` is git-ignored. Keep a copy somewhere safe.

### 2. Configure

```powershell
cd ..\terraform
Copy-Item backend.hcl.example backend.hcl
Copy-Item terraform.tfvars.example terraform.tfvars
notepad backend.hcl          # set the bucket name
notepad terraform.tfvars     # set the values listed above
```

Edit `github-oidc.tf` and `gitops/apps/platform.yaml` as well, push to GitHub and make the repo public.

### 3. Build the infrastructure (about 30 minutes)

```powershell
terraform init -backend-config="backend.hcl"
terraform plan -out tfplan               # about 137 resources
terraform apply "tfplan"
```

AWS then sends a subscription email to `alert_email`. Confirm it to receive security alerts.

### 4. Check the cluster

```powershell
aws eks update-kubeconfig --region ap-south-1 --name carelink-dev --profile carelink
kubectl get nodes                        # 3 nodes, Ready
kubectl -n argocd get applications       # 6 apps, Synced / Healthy after about 10 minutes
```

### 5. Connect GitHub and deploy the app

Add the two GitHub variables, set the workflow permissions to Read and write, then run Actions → CD → Run workflow. About 8 minutes later:

```powershell
kubectl -n carelink get pods             # backend, 2 frontends and mongodb Running
kubectl -n carelink get ingress carelink # ADDRESS is the app URL (http://...)
```

The CD bot commits image tags to `main` after each deploy, so pull before you push (`git config pull.rebase true`, then `git pull`). Before committing Terraform changes, run `terraform fmt -recursive infra`; CI checks the formatting.

### 6. Get the doctor invite code

```powershell
(aws secretsmanager get-secret-value --region ap-south-1 --secret-id carelink/dev/backend --query SecretString --output text | ConvertFrom-Json).DOCTOR_INVITE_CODE
```

Open the app and sign up as a doctor with this code. Then sign up as a patient in a private browser window and send a message.

---

## Destroying everything

Kubernetes, not Terraform, creates the load balancer and the disks, so delete them first. If you skip this, `terraform destroy` gets stuck and those resources keep running.

With Git Bash (or on macOS/Linux):

```bash
./scripts/destroy.sh
```

With PowerShell:

```powershell
$env:AWS_PROFILE = "carelink"
cd infra\terraform
kubectl -n argocd delete applications --all --wait=true --timeout=10m
kubectl delete ingress --all -A --timeout=5m
kubectl delete pvc --all -A --timeout=5m
kubectl delete pv --all --timeout=5m
Start-Sleep -Seconds 60
# the patient database volume is kept on purpose (reclaimPolicy Retain), so delete it explicitly:
aws ec2 describe-volumes --region ap-south-1 --filters "Name=tag:Backup,Values=carelink-dev" "Name=status,Values=available" --query "Volumes[].VolumeId" --output text |
  ForEach-Object { $_ -split "\s+" } | Where-Object { $_ } | ForEach-Object { aws ec2 delete-volume --region ap-south-1 --volume-id $_ }
terraform destroy
```

Afterwards, check EC2 → Load Balancers and EC2 → Volumes in `ap-south-1`. The state bucket from `infra/bootstrap` stays. Finally, deactivate the IAM access key you used.

---

## Local development

See [docs/LOCAL-DEVELOPMENT.md](docs/LOCAL-DEVELOPMENT.md) (Docker Compose).

## License

See [LICENSE](LICENSE).
