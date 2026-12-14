output "cluster_name" {
  value = module.eks.cluster_name
}

output "region" {
  value = var.region
}

output "configure_kubectl" {
  description = "Run this to point kubectl at the new cluster"
  value       = "aws eks update-kubeconfig --region ${var.region} --name ${module.eks.cluster_name}"
}

output "ecr_registry" {
  value = split("/", aws_ecr_repository.this["carelink-backend"].repository_url)[0]
}

output "github_actions_role_arn" {
  description = "Set as the AWS_ROLE_ARN variable in GitHub"
  value       = aws_iam_role.github_actions.arn
}

output "backend_secret_name" {
  value = aws_secretsmanager_secret.backend.name
}

output "doctor_invite_code_cmd" {
  description = "Prints the clinic invite code doctors need to sign up"
  value       = "aws secretsmanager get-secret-value --region ${var.region} --secret-id ${aws_secretsmanager_secret.backend.name} --query SecretString --output text | python3 -c 'import json,sys; print(json.load(sys.stdin)[\"DOCTOR_INVITE_CODE\"])'"
}

output "phi_bucket" {
  value = aws_s3_bucket.phi.bucket
}

output "phi_kms_key_arn" {
  value = aws_kms_key.phi.arn
}

output "application_log_group" {
  description = "Search the audit trail here with CloudWatch Logs Insights"
  value       = aws_cloudwatch_log_group.application.name
}

output "waf_web_acl_arn" {
  value = aws_wafv2_web_acl.this.arn
}

output "argocd_admin_password_cmd" {
  value = "kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
}
