# -----------------------------------------------------------------------------
# Audit logging (HIPAA §164.312(b) "Audit controls", §164.308(a)(1)(ii)(D)
# "Information system activity review").
#  1. CloudTrail: every AWS API call, plus every read/write of PHI objects in S3.
#  2. Application audit log: who viewed/sent which patient conversation, shipped
#     by Fluent Bit to a KMS-encrypted CloudWatch log group kept for 6 years.
#  3. An alarm when access is denied unusually often (possible snooping/attack).
# -----------------------------------------------------------------------------

# --- 1. CloudTrail -------------------------------------------------------------
resource "aws_s3_bucket" "cloudtrail" {
  count         = var.enable_cloudtrail ? 1 : 0
  bucket        = "${local.name}-cloudtrail-${local.account_id}"
  force_destroy = var.phi_bucket_force_destroy
}

resource "aws_s3_bucket_public_access_block" "cloudtrail" {
  count                   = var.enable_cloudtrail ? 1 : 0
  bucket                  = aws_s3_bucket.cloudtrail[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "cloudtrail" {
  count  = var.enable_cloudtrail ? 1 : 0
  bucket = aws_s3_bucket.cloudtrail[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.phi.arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "cloudtrail" {
  count  = var.enable_cloudtrail ? 1 : 0
  bucket = aws_s3_bucket.cloudtrail[0].id
  rule {
    id     = "retention"
    status = "Enabled"
    filter {}
    transition {
      days          = 90
      storage_class = "GLACIER_IR" # cheaper storage for old logs
    }
    expiration {
      days = var.audit_log_retention_days
    }
  }
}

locals {
  trail_name = "${local.name}-trail"
  trail_arn  = "arn:${local.partition}:cloudtrail:${var.region}:${local.account_id}:trail/${local.trail_name}"
}

data "aws_iam_policy_document" "cloudtrail_bucket" {
  count = var.enable_cloudtrail ? 1 : 0

  statement {
    sid       = "AclCheck"
    actions   = ["s3:GetBucketAcl"]
    resources = [aws_s3_bucket.cloudtrail[0].arn]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid       = "Write"
    actions   = ["s3:PutObject"]
    resources = ["${aws_s3_bucket.cloudtrail[0].arn}/AWSLogs/${local.account_id}/*"]
    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }
    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = [local.trail_arn]
    }
  }

  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.cloudtrail[0].arn,
      "${aws_s3_bucket.cloudtrail[0].arn}/*",
    ]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "cloudtrail" {
  count      = var.enable_cloudtrail ? 1 : 0
  bucket     = aws_s3_bucket.cloudtrail[0].id
  policy     = data.aws_iam_policy_document.cloudtrail_bucket[0].json
  depends_on = [aws_s3_bucket_public_access_block.cloudtrail]
}

resource "aws_cloudtrail" "this" {
  count = var.enable_cloudtrail ? 1 : 0

  name                          = local.trail_name
  s3_bucket_name                = aws_s3_bucket.cloudtrail[0].id
  kms_key_id                    = aws_kms_key.phi.arn
  is_multi_region_trail         = true
  include_global_service_events = true
  enable_log_file_validation    = true # detects tampering with the log files

  event_selector {
    read_write_type           = "All"
    include_management_events = true

    # Data events: record every read and write of PHI objects
    data_resource {
      type   = "AWS::S3::Object"
      values = ["${aws_s3_bucket.phi.arn}/"]
    }
  }

  depends_on = [aws_s3_bucket_policy.cloudtrail]
}

# --- 2. Application audit log ----------------------------------------------------
resource "aws_cloudwatch_log_group" "application" {
  name              = "/${var.project}/${var.environment}/application"
  retention_in_days = var.audit_log_retention_days
  kms_key_id        = aws_kms_key.phi.arn
}

# IAM role for Fluent Bit (EKS Pod Identity): write to this one log group only
module "fluent_bit_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                 = "${local.name}-fluent-bit"
  attach_custom_policy = true
  policy_statements = [
    {
      sid       = "WriteAppLogs"
      actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
      resources = ["${aws_cloudwatch_log_group.application.arn}:*"]
    },
  ]

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "logging"
      service_account = "fluent-bit"
    }
  }
}

# --- 3. Alert on repeated denied access -------------------------------------------
resource "aws_cloudwatch_log_metric_filter" "denied_access" {
  name           = "${local.name}-denied-phi-access"
  log_group_name = aws_cloudwatch_log_group.application.name
  pattern        = "{ $.log_type = \"audit\" && $.outcome = \"denied\" }"

  metric_transformation {
    name      = "DeniedAccess"
    namespace = "${var.project}/${var.environment}/Security"
    value     = "1"
  }
}

resource "aws_sns_topic" "security_alerts" {
  name              = "${local.name}-security-alerts"
  kms_master_key_id = aws_kms_key.phi.id
}

resource "aws_sns_topic_subscription" "security_alerts_email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.security_alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_metric_alarm" "denied_access" {
  alarm_name          = "${local.name}-many-denied-access-attempts"
  alarm_description   = "More than 20 denied logins/PHI access attempts in 5 minutes"
  namespace           = "${var.project}/${var.environment}/Security"
  metric_name         = "DeniedAccess"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 20
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.security_alerts.arn]
}
