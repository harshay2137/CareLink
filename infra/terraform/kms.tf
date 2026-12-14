# -----------------------------------------------------------------------------
# One customer-managed KMS key encrypts every place PHI or audit data can rest:
# Kubernetes Secrets (EKS envelope encryption), the MongoDB EBS volume and its
# backups, the PHI S3 bucket, Secrets Manager, ECR, CloudWatch logs and CloudTrail.
# Rotated yearly. Every use of the key is recorded in CloudTrail.
# (HIPAA §164.312(a)(2)(iv) "Encryption and decryption", §164.312(e)(2)(ii))
# -----------------------------------------------------------------------------
data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  account_id = data.aws_caller_identity.current.account_id
  partition  = data.aws_partition.current.partition
}

data "aws_iam_policy_document" "kms" {
  # The account's IAM policies decide who else may use the key
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:${local.partition}:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid       = "CloudWatchLogs"
    actions   = ["kms:Encrypt*", "kms:Decrypt*", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["logs.${var.region}.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:${local.partition}:logs:${var.region}:${local.account_id}:log-group:*"]
    }
  }

  statement {
    sid       = "CloudTrailEncrypt"
    actions   = ["kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringLike"
      variable = "kms:EncryptionContext:aws:cloudtrail:arn"
      values   = ["arn:${local.partition}:cloudtrail:*:${local.account_id}:trail/*"]
    }
  }

  statement {
    sid       = "AlertPublishers" # CloudWatch alarms and EventBridge publish to the encrypted SNS topic
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com", "cloudwatch.amazonaws.com"]
    }
  }

  statement {
    sid       = "CloudTrailDescribe"
    actions   = ["kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
  }
}

resource "aws_kms_key" "phi" {
  description             = "${local.name}: encrypts PHI, secrets, backups and audit logs"
  enable_key_rotation     = true
  deletion_window_in_days = 7 # demo setting; use 30 in production
  policy                  = data.aws_iam_policy_document.kms.json
}

resource "aws_kms_alias" "phi" {
  name          = "alias/${local.name}-phi"
  target_key_id = aws_kms_key.phi.key_id
}
