# App secrets live in AWS Secrets Manager. External Secrets Operator (installed
# by Argo CD) copies them into a Kubernetes Secret, so nothing sensitive is in Git.

resource "random_password" "jwt" {
  length  = 64
  special = false
}

resource "random_password" "mongo" {
  length  = 32
  special = false # keeps the MongoDB connection string URL-safe
}

# Clinic invite code: only people who have it can register as doctors
resource "random_password" "doctor_invite" {
  length  = 16
  special = false
}

resource "aws_secretsmanager_secret" "backend" {
  name                    = "${var.project}/${var.environment}/backend"
  description             = "CareLink backend secrets"
  kms_key_id              = aws_kms_key.phi.arn
  recovery_window_in_days = 0 # delete immediately on destroy so the name can be reused
}

resource "aws_secretsmanager_secret_version" "backend" {
  secret_id = aws_secretsmanager_secret.backend.id
  secret_string = jsonencode({
    JWT_SECRET          = random_password.jwt.result
    MONGO_ROOT_PASSWORD = random_password.mongo.result
    DOCTOR_INVITE_CODE  = random_password.doctor_invite.result
  })
}

# IAM role for External Secrets Operator: read-only on this one secret
module "external_secrets_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                                  = "${local.name}-external-secrets"
  attach_external_secrets_policy        = true
  external_secrets_secrets_manager_arns = [aws_secretsmanager_secret.backend.arn]
  external_secrets_kms_key_arns         = [aws_kms_key.phi.arn]
  external_secrets_create_permission    = false

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "external-secrets"
      service_account = "external-secrets"
    }
  }
}
