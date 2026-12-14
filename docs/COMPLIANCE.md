# CareLink: HIPAA Security Rule control mapping

CareLink stores **protected health information (PHI)**: conversations between patients and doctors, and the photos they share. This page shows how each technical safeguard of the HIPAA Security Rule (45 CFR Part 164, Subpart C) is covered by this project, and where to find it in the code.

> **Important:** no software is "HIPAA compliant" by itself. Compliance also needs a signed **Business Associate Addendum (BAA)** with AWS (accept it in *AWS Artifact*), only HIPAA-eligible AWS services, risk assessments, policies, workforce training and incident response. This project implements the *technical* controls, and the infrastructure is built so the rest can be added. The same controls also support India's **Digital Personal Data Protection (DPDP) Act**: the default region is `ap-south-1` (Mumbai), so patient data stays in India.

## Technical safeguards (§164.312)

| HIPAA requirement | How CareLink implements it | Where |
|---|---|---|
| **Access control** §164.312(a)(1) | Role-based access: patients can only see and message doctors; doctors see patients and colleagues. Checked on every API call. | `backend/src/lib/careTeam.js`, `message.controller.js` |
| Unique user identification §164.312(a)(2)(i) | Every user has a unique account; every audit event records the user ID and role. | `user.model.js`, `lib/audit.js` |
| Emergency access §164.312(a)(2)(ii) | Break-glass access through the EKS cluster-admin access entry and the KMS key's account-root policy, both logged in CloudTrail. | `eks.tf`, `kms.tf` |
| Automatic logoff §164.312(a)(2)(iii) | Sessions expire after 30 minutes (`SESSION_TTL_MINUTES`). The browser is sent back to login on expiry. | `lib/utils.js`, `frontend/src/lib/axios.js` |
| Encryption at rest §164.312(a)(2)(iv) | One customer-managed KMS key with yearly rotation encrypts the MongoDB EBS volume, its backups, the S3 image bucket, Kubernetes Secrets (EKS envelope encryption), Secrets Manager, ECR, CloudWatch logs and CloudTrail. | `kms.tf`, `eks.tf`, `phi-storage.tf` |
| **Audit controls** §164.312(b) | (1) App audit trail: login, logout, signup, conversation viewed, message sent, profile changed, access denied. It records who, what, whom, when, IP and outcome, but never message content. Logs go to a KMS-encrypted CloudWatch log group kept for 6 years. (2) CloudTrail records all AWS API calls and every read/write of PHI objects in S3, with log-file validation. (3) EKS control-plane audit log. (4) VPC flow logs and WAF logs. | `lib/audit.js`, `logging.tf`, `vpc.tf`, `waf.tf` |
| **Integrity** §164.312(c)(1) | S3 versioning on the PHI bucket; CloudTrail log-file integrity validation; immutable, scanned container images; GitOps, so every change to the running system is a reviewed Git commit. | `phi-storage.tf`, `logging.tf`, `ecr.tf` |
| **Person or entity authentication** §164.312(d) | Passwords hashed with bcrypt (cost 12); login rate limiting; doctors can only register with a clinic invite code held in Secrets Manager; WebSockets are authenticated with the session cookie. | `auth.controller.js`, `index.js`, `lib/socket.js` |
| **Transmission security** §164.312(e)(1) | HTTPS with TLS 1.2+ on the ALB when an ACM certificate is set (required before real PHI); S3 bucket policies deny non-TLS requests; images are served only via 15-minute pre-signed URLs. | `helm/carelink/templates/ingress.yaml`, `phi-storage.tf`, `lib/storage.js` |

## Administrative safeguards supported (§164.308)

| Requirement | Support in this project |
|---|---|
| Information system activity review §164.308(a)(1)(ii)(D) | Audit log searchable with CloudWatch Logs Insights (queries in the README); CloudWatch alarm on spikes of denied access. |
| Protection from malicious software §164.308(a)(5)(ii)(B) | Trivy image and secret scans in CI/CD (CRITICAL vulnerabilities block a release); ECR scan-on-push; GuardDuty threat detection including EKS runtime monitoring; AWS WAF managed rule sets. |
| Log-in monitoring §164.308(a)(5)(ii)(C) | Failed logins are audited; WAF rate limiting and app rate limiting slow brute-force attacks; alerts go to SNS/email. |
| Password management §164.308(a)(5)(ii)(D) | Minimum length 8, bcrypt hashing, no passwords in logs. |
| Data backup plan §164.308(a)(7)(ii)(A) | AWS Backup takes a daily backup of the patient database volume, kept 35 days in a KMS-encrypted vault. The S3 bucket is versioned. |
| Disaster recovery §164.308(a)(7)(ii)(B) | Entire platform rebuilt from code (Terraform + Argo CD); database restored from AWS Backup. |
| Business associate contracts §164.308(b) | Images moved from a third-party service (Cloudinary) into your own AWS account, so the only business associate is AWS, which offers a BAA. |

## Documentation retention (§164.316(b)(2)(i))

Application audit logs, EKS control-plane logs and CloudTrail are kept for **6 years** (`audit_log_retention_days = 2192`). CloudTrail logs move to S3 Glacier Instant Retrieval after 90 days to keep the cost low.

## Least privilege (no long-lived credentials)

| Identity | Can do | How |
|---|---|---|
| GitHub Actions | Push images to the 2 ECR repos, only from `main` | OIDC role, `github-oidc.tf` |
| Backend pod | Read/write objects in the PHI bucket, use the PHI key | EKS Pod Identity, `phi-storage.tf` |
| External Secrets | Read the one CareLink secret | EKS Pod Identity, `secrets.tf` |
| Fluent Bit | Write to the one application log group | EKS Pod Identity, `logging.tf` |
| EBS CSI driver | Create volumes encrypted with the PHI key | EKS Pod Identity, `eks.tf` |
| AWS Backup | Back up tagged volumes | IAM role, `backup.tf` |

## Known gaps before a real production launch

- Sign the **AWS BAA** in AWS Artifact, and use only HIPAA-eligible services.
- Set `ingress.certificateArn` so **all traffic is HTTPS**. Without it PHI travels unencrypted between the browser and AWS.
- Restrict the Kubernetes API with `api_allowed_cidrs`, or make the endpoint private and use a VPN.
- MongoDB runs inside the cluster without TLS between the backend and the database (the traffic is isolated by NetworkPolicy and stays inside the VPC). For production, use a managed database with TLS and point-in-time recovery, such as MongoDB Atlas (which offers a BAA) or Amazon DocumentDB.
- Add MFA for doctors (e.g. Amazon Cognito) and a proper doctor-verification workflow instead of a shared invite code.
- Patients' consent records, data-export and deletion requests (DPDP Act rights), and a breach-notification runbook.
- Turn on AWS Config with the "Operational Best Practices for HIPAA Security" conformance pack, plus AWS Security Hub.
