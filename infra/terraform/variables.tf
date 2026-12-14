variable "region" {
  description = "AWS region (ap-south-1 = Mumbai)"
  type        = string
  default     = "ap-south-1"
}

variable "project" {
  description = "Name prefix for every resource"
  type        = string
  default     = "carelink"
}

variable "environment" {
  type    = string
  default = "dev"
}

variable "kubernetes_version" {
  description = "EKS Kubernetes version. Keep it in EKS *standard* support, extended support costs 6x more per hour."
  type        = string
  default     = "1.36"
}

variable "vpc_cidr" {
  type    = string
  default = "10.0.0.0/16"
}

variable "node_instance_types" {
  description = "Several similar types give Spot more capacity pools to pick from"
  type        = list(string)
  default     = ["t3.medium", "t3a.medium"]
}

variable "node_capacity_type" {
  description = "SPOT (cheap, can be interrupted) or ON_DEMAND"
  type        = string
  default     = "SPOT"
}

variable "node_min_size" {
  type    = number
  default = 2
}

variable "node_desired_size" {
  type    = number
  default = 3
}

variable "node_max_size" {
  type    = number
  default = 5
}

variable "github_repo" {
  description = "GitHub repo (owner/name) allowed to push images to ECR through OIDC"
  type        = string
  default     = "harshay2137/CareLink"
}

variable "create_github_oidc_provider" {
  description = "Set to false if your AWS account already has the token.actions.githubusercontent.com OIDC provider"
  type        = bool
  default     = true
}

variable "gitops_repo_url" {
  description = "Git repo Argo CD watches"
  type        = string
  default     = "https://github.com/harshay2137/CareLink.git"
}

variable "gitops_revision" {
  type    = string
  default = "main"
}

variable "api_allowed_cidrs" {
  description = "Who may reach the EKS API endpoint. Restrict to your office/home IP, e.g. [\"203.0.113.10/32\"]"
  type        = list(string)
  default     = ["0.0.0.0/0"]
}

# --- Healthcare / HIPAA-aligned controls ------------------------------------

variable "audit_log_retention_days" {
  description = "Retention for application audit logs and CloudTrail. HIPAA asks for 6 years of documentation (2192 days)."
  type        = number
  default     = 2192
}

variable "network_log_retention_days" {
  description = "Retention for VPC flow logs and WAF logs"
  type        = number
  default     = 90
}

variable "backup_retention_days" {
  description = "How long daily backups of the patient database volume are kept"
  type        = number
  default     = 35
}

variable "enable_cloudtrail" {
  description = "Create a CloudTrail trail (set false if your AWS Organization already has one)"
  type        = bool
  default     = true
}

variable "enable_guardduty" {
  description = "Enable GuardDuty threat detection incl. EKS audit-log monitoring (set false if this account already has a detector)"
  type        = bool
  default     = true
}

variable "phi_bucket_force_destroy" {
  description = "Allow terraform destroy to delete the PHI bucket even if it holds files. Keep true only for demo environments."
  type        = bool
  default     = true
}

variable "alert_email" {
  description = "Optional: email that receives security alerts (e.g. many denied PHI access attempts)"
  type        = string
  default     = ""
}
