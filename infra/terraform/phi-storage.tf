# -----------------------------------------------------------------------------
# Private S3 bucket for images shared in consultations and profile photos.
# PHI stays inside your AWS account (no third-party image service), encrypted
# with the KMS key, versioned, never public, and only reachable over TLS.
# Every read and write is recorded by CloudTrail data events (see logging.tf).
# -----------------------------------------------------------------------------
resource "aws_s3_bucket" "phi" {
  bucket        = "${local.name}-phi-${local.account_id}"
  force_destroy = var.phi_bucket_force_destroy
}

resource "aws_s3_bucket_ownership_controls" "phi" {
  bucket = aws_s3_bucket.phi.id
  rule {
    object_ownership = "BucketOwnerEnforced" # disables ACLs
  }
}

resource "aws_s3_bucket_public_access_block" "phi" {
  bucket                  = aws_s3_bucket.phi.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "phi" {
  bucket = aws_s3_bucket.phi.id
  versioning_configuration {
    status = "Enabled" # protects against accidental deletion or overwrite
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "phi" {
  bucket = aws_s3_bucket.phi.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = aws_kms_key.phi.arn
    }
    bucket_key_enabled = true # fewer KMS calls, lower cost
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "phi" {
  bucket = aws_s3_bucket.phi.id
  rule {
    id     = "expire-old-versions"
    status = "Enabled"
    filter {}
    noncurrent_version_expiration {
      noncurrent_days = 90
    }
  }
}

data "aws_iam_policy_document" "phi_bucket" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      aws_s3_bucket.phi.arn,
      "${aws_s3_bucket.phi.arn}/*",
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

resource "aws_s3_bucket_policy" "phi" {
  bucket     = aws_s3_bucket.phi.id
  policy     = data.aws_iam_policy_document.phi_bucket.json
  depends_on = [aws_s3_bucket_public_access_block.phi]
}

# The backend pod's IAM role (EKS Pod Identity): read/write objects in this bucket only
module "backend_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                 = "${local.name}-backend"
  attach_custom_policy = true
  policy_statements = [
    {
      sid       = "PhiObjects"
      actions   = ["s3:GetObject", "s3:PutObject"]
      resources = ["${aws_s3_bucket.phi.arn}/*"]
    },
    {
      sid       = "PhiKey"
      actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
      resources = [aws_kms_key.phi.arn]
    },
  ]

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = local.app_namespace
      service_account = "${var.project}-backend"
    }
  }
}
