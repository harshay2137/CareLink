data "aws_availability_zones" "available" {
  filter {
    name   = "opt-in-status"
    values = ["opt-in-not-required"]
  }
}

locals {
  name = "${var.project}-${var.environment}"
  azs  = slice(data.aws_availability_zones.available.names, 0, 3)

  tags = {
    Project     = var.project
    Environment = var.environment
    ManagedBy   = "terraform"
    Repository  = var.github_repo
    DataClass   = "PHI" # this environment stores protected health information
    Compliance  = "HIPAA-aligned"
  }

  app_namespace = var.project
}

# 3 AZs: public subnets for the ALB + NAT, private subnets for the EKS nodes.
module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 6.9"

  name = local.name
  cidr = var.vpc_cidr
  azs  = local.azs

  private_subnets = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 4, i)]
  public_subnets  = [for i, _ in local.azs : cidrsubnet(var.vpc_cidr, 8, i + 48)]

  enable_nat_gateway = true
  # One NAT gateway instead of one per AZ saves ~$80/month. For production use one per AZ.
  single_nat_gateway   = true
  enable_dns_hostnames = true

  # VPC flow logs: record of every network connection, KMS-encrypted (HIPAA audit/forensics)
  enable_flow_log                                 = true
  create_flow_log_cloudwatch_log_group            = true
  create_flow_log_cloudwatch_iam_role             = true
  flow_log_max_aggregation_interval               = 600
  flow_log_cloudwatch_log_group_retention_in_days = var.network_log_retention_days
  flow_log_cloudwatch_log_group_kms_key_id        = aws_kms_key.phi.arn

  # Tags the AWS Load Balancer Controller uses to find subnets
  public_subnet_tags = {
    "kubernetes.io/role/elb" = 1
  }
  private_subnet_tags = {
    "kubernetes.io/role/internal-elb" = 1
  }
}
