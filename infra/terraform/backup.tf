# -----------------------------------------------------------------------------
# Daily backups of the patient database volume (HIPAA §164.308(a)(7)
# "Contingency plan": data backup and disaster recovery).
# The EBS volume gets the Backup=<name> tag from the "gp3-phi" StorageClass.
# -----------------------------------------------------------------------------
resource "aws_backup_vault" "this" {
  name          = "${local.name}-vault"
  kms_key_arn   = aws_kms_key.phi.arn
  force_destroy = var.phi_bucket_force_destroy
}

resource "aws_backup_plan" "this" {
  name = "${local.name}-daily"

  rule {
    rule_name         = "daily"
    target_vault_name = aws_backup_vault.this.name
    schedule          = "cron(30 20 * * ? *)" # 02:00 IST
    start_window      = 60
    completion_window = 180

    lifecycle {
      delete_after = var.backup_retention_days
    }
  }
}

data "aws_iam_policy_document" "backup_trust" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["backup.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "backup" {
  name               = "${local.name}-backup"
  assume_role_policy = data.aws_iam_policy_document.backup_trust.json
}

resource "aws_iam_role_policy_attachment" "backup" {
  for_each = toset([
    "arn:${local.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForBackup",
    "arn:${local.partition}:iam::aws:policy/service-role/AWSBackupServiceRolePolicyForRestores",
  ])
  role       = aws_iam_role.backup.name
  policy_arn = each.value
}

# The volumes are encrypted with the PHI key, so AWS Backup needs to use it
resource "aws_iam_role_policy" "backup_kms" {
  name = "use-phi-key"
  role = aws_iam_role.backup.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = ["kms:Decrypt", "kms:Encrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:DescribeKey", "kms:CreateGrant"]
      Resource = aws_kms_key.phi.arn
    }]
  })
}

resource "aws_backup_selection" "ebs" {
  name         = "${local.name}-phi-volumes"
  plan_id      = aws_backup_plan.this.id
  iam_role_arn = aws_iam_role.backup.arn

  selection_tag {
    type  = "STRINGEQUALS"
    key   = "Backup"
    value = local.name
  }
}
