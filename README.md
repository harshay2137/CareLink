# CareLink: HIPAA-aligned patient–doctor messaging on Amazon EKS

**CareLink** is a secure, real-time messaging app for healthcare. Patients message their doctors, share photos of symptoms and follow up after visits. Doctors talk to their patients and consult colleagues.

The project is a **healthcare cloud platform** built the way hospitals and health-tech companies run patient data on AWS:

- Patient data (PHI) is encrypted everywhere with a customer-managed KMS key.
- Every access to a patient conversation is written to an audit trail that is kept for 6 years.
- Nightly backups of the patient database are encrypted.
- AWS WAF and GuardDuty protect the app and detect threats.
- Sessions log out automatically and access is limited by role.
- There are no passwords or AWS keys in Git, in GitHub or in the code.

Terraform builds the infrastructure. GitHub Actions builds, scans and ships the app. Argo CD deploys everything from Git.

![Terraform](https://img.shields.io/badge/Terraform-7B42BC?style=for-the-badge&logo=terraform&logoColor=white)
![AWS](https://img.shields.io/badge/AWS-232F3E?style=for-the-badge&logo=amazonwebservices&logoColor=white)
![Kubernetes](https://img.shields.io/badge/EKS-326CE5?style=for-the-badge&logo=kubernetes&logoColor=white)
![Argo CD](https://img.shields.io/badge/Argo%20CD-EF7B4D?style=for-the-badge&logo=argo&logoColor=white)
![Helm](https://img.shields.io/badge/Helm-0F1689?style=for-the-badge&logo=helm&logoColor=white)
![GitHub Actions](https://img.shields.io/badge/GitHub%20Actions-2088FF?style=for-the-badge&logo=githubactions&logoColor=white)
![Prometheus](https://img.shields.io/badge/Prometheus-E6522C?style=for-the-badge&logo=prometheus&logoColor=white)
![HIPAA aligned](https://img.shields.io/badge/HIPAA-aligned-2E7D32?style=for-the-badge)

> **Compliance note:** this project implements the HIPAA Security Rule's *technical* safeguards. Being HIPAA compliant also requires a signed AWS Business Associate Addendum, policies, risk assessments and training. See [docs/COMPLIANCE.md](docs/COMPLIANCE.md) for the full control mapping and the remaining gaps. Use **demo data only** unless those are in place.

---

## Healthcare features

| Feature | Why it matters in healthcare |
|---|---|
| **Patient and doctor roles** | Patients can only see and message doctors. Doctors see patients and colleagues. Enforced on the server for every request. |
| **Verified doctor sign-up** | Registering as a doctor needs a clinic invite code. Terraform generates it and stores it in AWS Secrets Manager. |
| **PHI audit trail** | Every login, logout, conversation opened, message sent and denied access is logged as JSON: who, whom, when, IP address and result. Message text is never logged. |
| **Automatic logoff** | Sessions end after 30 minutes; the browser goes back to the login page. |
| **Private photo storage** | Images go to a private, KMS-encrypted S3 bucket in *your* AWS account, not a third-party image service. The browser only gets links that expire after 15 minutes. |
| **Secure real-time chat** | WebSocket connections are authenticated with the session cookie. (The original app trusted a user ID sent by the browser, so anyone could read other people's messages.) |
| **Brute-force protection** | Login rate limits in the app, plus a WAF rate limit on the load balancer. |

---

## Architecture

```mermaid
flowchart LR
    dev([Developer]) -- git push --> gh[GitHub repo]

    subgraph cicd [GitHub Actions]
        ci[CI on pull requests<br/>build · Trivy image, secret and IaC scans<br/>terraform validate · helm lint]
        cd[CD on main<br/>build · scan · push<br/>commit new image tag]
    end
    gh --> ci
    gh --> cd
    cd -- OIDC, no stored keys --> ecr[(Amazon ECR<br/>KMS)]
    cd -- updates values.yaml --> gh

    users([Patients & doctors]) -- HTTPS --> waf[AWS WAF]

    subgraph AWS [AWS ap-south-1 · data stays in India]
        waf --> alb[Application Load Balancer]
        subgraph VPC [VPC · 3 AZs · flow logs]
            subgraph EKS [Amazon EKS · Secrets encrypted with KMS]
                argo[Argo CD]
                fe[Frontend<br/>React + nginx]
                be[Backend<br/>Node.js + Socket.io<br/>RBAC · audit log]
                db[(MongoDB<br/>EBS gp3 · KMS)]
                fb[Fluent Bit]
                eso[External Secrets]
                mon[Prometheus + Grafana]
            end
        end
        s3[(S3 PHI bucket<br/>KMS · versioned · private)]
        sm[(Secrets Manager<br/>KMS)]
        cw[(CloudWatch Logs<br/>audit trail · 6 years · KMS)]
        trail[CloudTrail<br/>incl. S3 data events]
        bk[AWS Backup<br/>daily · 35 days]
        gd[GuardDuty<br/>EKS audit + runtime]
        kms{{KMS customer key}}
    end

    alb -- / --> fe
    alb -- /api, /socket.io --> be
    be --> db
    be -- Pod Identity --> s3
    eso -- Pod Identity --> sm
    fb --> cw
    bk -. snapshots .-> db
    argo -- watches Git --> gh
    kms -. encrypts .-> s3 & sm & cw & db
```

### How a code change reaches production

1. You push a change to `backend/` or `frontend/` on `main`.
2. The **CD workflow** logs in to AWS with GitHub OIDC (a short-lived token, no stored keys). It builds both images and scans them with Trivy; a CRITICAL vulnerability stops the release. Then it pushes them to ECR, tagged with the commit SHA.
3. The workflow commits the new tag to `helm/carelink/values.yaml`.
4. **Argo CD** sees the commit and runs a rolling update. Every change to production is a reviewed Git commit, so there's a complete change history, and a rollback is a `git revert`.

---

## What this project shows

| Area | What's used |
|---|---|
| Infrastructure as Code | Terraform with community modules (VPC, EKS, Pod Identity); S3 remote state with native locking |
| Healthcare security | KMS customer key for all PHI; CloudTrail with S3 data events and log validation; VPC flow logs; AWS WAF; GuardDuty (EKS audit logs + runtime monitoring); AWS Backup; 6-year log retention; security alerts to SNS/email |
| Networking | VPC across 3 AZs, private node subnets, public ALB subnets, NAT gateway, default-deny NetworkPolicies |
| Kubernetes | EKS 1.36, managed node group (AL2023, Spot), VPC CNI with network policies, EBS CSI, metrics-server, Pod Identity |
| GitOps | Argo CD "app of apps", auto-sync, self-heal, prune |
| CI/CD | GitHub Actions: build, Trivy (images, secrets, IaC), push to ECR, GitOps commit; actions pinned to commit SHAs; Dependabot |
| Secrets | AWS Secrets Manager + External Secrets Operator; nothing secret in Git |
| Observability | Prometheus, Grafana, Alertmanager; application and audit logs in CloudWatch via Fluent Bit |
| Resilience | HPA, PodDisruptionBudget, spread across zones, probes, nightly backups |

---

## Repository layout

```
.
├── backend/                 Node.js API: roles, audit log, S3 storage, session timeout
├── frontend/                React app (patient/doctor sign-up), unprivileged nginx
├── infra/
│   ├── bootstrap/           S3 bucket for Terraform state (run once)
│   └── terraform/
│       ├── vpc.tf, eks.tf, ecr.tf, github-oidc.tf, platform.tf     core platform
│       ├── kms.tf, phi-storage.tf, secrets.tf                         encryption and PHI storage
│       ├── logging.tf, waf.tf, guardduty.tf, backup.tf                audit, protection, backup
├── helm/carelink/           Helm chart for the app
├── gitops/                  Argo CD apps: monitoring, external-secrets, platform config
├── .github/workflows/       ci.yml (pull requests), cd.yml (deploy on main)
├── scripts/                 get-urls.sh, destroy.sh
└── docs/                    COMPLIANCE.md (HIPAA mapping), LOCAL-DEVELOPMENT.md
```

---

## Cost: read this first

This runs real AWS resources. Approximate cost in **ap-south-1 (Mumbai)** while running:

| Resource | Approx. per day |
|---|---|
| EKS control plane | $2.40 |
| NAT gateway + data | $1.10–1.50 |
| Application Load Balancer | $0.60 |
| 3 × t3.medium Spot nodes | $0.90–1.30 |
| AWS WAF (web ACL + 4 rules) | $0.30 |
| KMS key, CloudTrail data events, flow logs, CloudWatch logs, Backup, EBS, Secrets Manager | $0.30–0.60 |
| GuardDuty | free for 30 days, then usage-based |
| **Total** | **≈ $6–7 per day** |

**Build it, test it, record a demo, then run `scripts/destroy.sh`.** EKS is not in the Free Tier. Set an AWS Budget alert (e.g. $25) before you start.

---

## Prerequisites

- AWS account with admin access for the first build, and the [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html) configured
- [Terraform](https://developer.hashicorp.com/terraform/install) ≥ 1.11 and [kubectl](https://kubernetes.io/docs/tasks/tools/)
- This repo pushed to GitHub (public, so Argo CD can read it)

---

## Step-by-step deployment

### 1. Point the project at your repo

If your repo isn't `harshay2137/CareLink`, change it in `infra/terraform/terraform.tfvars` and `gitops/apps/platform.yaml`. For another region, also change `gitops/platform/cluster-secret-store.yaml`. Push to `main`.

### 2. Create the Terraform state bucket (once)

```bash
cd infra/bootstrap && terraform init && terraform apply
```

### 3. Configure Terraform

```bash
cd ../terraform
cp backend.hcl.example backend.hcl             # bucket name from step 2
cp terraform.tfvars.example terraform.tfvars   # set alert_email and api_allowed_cidrs
```

If your account already has a GitHub OIDC provider, a CloudTrail trail or a GuardDuty detector, set `create_github_oidc_provider`, `enable_cloudtrail` or `enable_guardduty` to `false`.

### 4. Build the infrastructure (≈ 25 minutes)

```bash
terraform init -backend-config=backend.hcl
terraform plan -out tfplan
terraform apply tfplan
```

If you set `alert_email`, confirm the subscription email from AWS.

### 5. Connect kubectl

```bash
$(terraform output -raw configure_kubectl)
kubectl -n argocd get applications     # carelink, fluent-bit, monitoring, external-secrets, platform
```

The `carelink` Deployments show 0 replicas until the first images are built.

### 6. Connect GitHub Actions to AWS

In GitHub, open **Settings → Secrets and variables → Actions → Variables** and add:

- `AWS_REGION` = `ap-south-1`
- `AWS_ROLE_ARN` = the output of `terraform output -raw github_actions_role_arn`

Then open **Settings → Actions → General → Workflow permissions** and choose **Read and write**.

### 7. First deployment

**Actions → CD → Run workflow**. About 3 minutes later:

```bash
kubectl -n carelink get pods,ingress
```

### 8. Try it as a doctor and a patient

```bash
./scripts/get-urls.sh                                  # app URL, Argo CD and Grafana logins
eval "$(terraform -chdir=infra/terraform output -raw doctor_invite_code_cmd)"   # clinic invite code
```

1. In one browser, **sign up as a Doctor** with the invite code and a specialty.
2. In a private window, **sign up as a Patient**. The patient sees only doctors in the sidebar.
3. Chat and share a photo. The photo lands in the encrypted S3 bucket.
4. Wait 30 minutes, or delete the cookie, and you're sent back to login.

### 9. Review the audit trail (CloudWatch Logs Insights)

In **CloudWatch → Logs Insights**, select the log group from `terraform output application_log_group` and run:

```
fields @timestamp, action, outcome, actor_role, actor_id, target_id, source_ip
| filter log_type = "audit"
| sort @timestamp desc
| limit 100
```

```
# Who opened a given patient's conversations?
filter log_type = "audit" and action = "messages.read" and target_id = "<patient-id>"
| stats count() by actor_id, actor_role
```

```
# Failed logins and denied access by IP
filter log_type = "audit" and outcome = "denied"
| stats count() as attempts by source_ip, action
| sort attempts desc
```

To see the PHI bucket activity, look in **CloudTrail → Event history** and the trail's S3 data events.

### 10. Demo the platform

```bash
kubectl -n carelink delete deployment frontend               # Argo CD self-heals it
kubectl -n carelink scale deployment backend --replicas=3    # Argo CD reverts drift
kubectl -n carelink run load --rm -it --image=busybox:1.36 --restart=Never -- \
  /bin/sh -c "while true; do wget -q -O- http://frontend >/dev/null; done"   # watch: kubectl -n carelink get hpa -w
```

The NetworkPolicies allow the frontend port, so the load test works. Any pod other than the backend is blocked from MongoDB. Try it:

```bash
kubectl -n carelink run probe --rm -it --image=busybox:1.36 --restart=Never -- nc -zv -w 3 mongodb 27017
```

### 11. HTTPS (required before any real patient data)

1. Request a public certificate in **ACM** (same region) for e.g. `carelink.example.com`.
2. In `helm/carelink/values.yaml` set `ingress.host` and `ingress.certificateArn`, then commit and push.
3. Point a DNS record at the ALB.

The ALB then serves TLS 1.2+ only, redirects HTTP to HTTPS, and the session cookie is marked `Secure`.

### 12. Destroy everything

```bash
./scripts/destroy.sh
```

The script asks you to type the cluster name, because it **deletes all patient data**. It removes the Argo CD apps (ALB, volumes) and the retained database volume, then runs `terraform destroy`. Afterwards, check *EC2 → Load Balancers* and *EC2 → Volumes*.

---

## Troubleshooting

| Symptom | Check |
|---|---|
| Pods in `ImagePullBackOff` | Has the CD workflow run? `kubectl -n carelink describe pod <name>` |
| `carelink-secrets` missing | `kubectl get clustersecretstore,externalsecret -A`; logs of `external-secrets` |
| Photo upload fails | Backend logs: `kubectl -n carelink logs deploy/backend`. Check that `PHI_BUCKET` is set and the pod identity association exists. |
| No logs in CloudWatch | `kubectl -n logging logs ds/fluent-bit` |
| Doctor sign-up rejected | Use the invite code from step 8 |
| Logged out right after login | HTTP with `certificateArn` set, or HTTPS without it |
| ALB returns 403 | Blocked by WAF. See the `aws-waf-logs-carelink-dev` log group. |
| CD fails at "Commit and push" | Workflow permissions must be *Read and write* |
| `terraform destroy` hangs on the VPC | A load balancer or ENI is left over; delete it in the EC2 console |

---

## Known limitations and next steps

See [docs/COMPLIANCE.md](docs/COMPLIANCE.md#known-gaps-before-a-real-production-launch) for the full list. The main ones:

- The backend runs 1 replica: Socket.io keeps online users in memory. Next step: the Redis adapter on ElastiCache.
- MongoDB runs in the cluster. For production, use MongoDB Atlas (with a BAA) or Amazon DocumentDB.
- Add MFA for doctors (Amazon Cognito), AWS Config's HIPAA conformance pack and Security Hub, and FHIR integration (AWS HealthLake) for medical records.

## Local development

See [docs/LOCAL-DEVELOPMENT.md](docs/LOCAL-DEVELOPMENT.md).

## License

See [LICENSE](LICENSE).
