# IAM role for the EBS CSI driver (gives MongoDB a persistent gp3 volume).
# The association to the driver's service account is made by the EKS add-on below.
module "ebs_csi_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                      = "${local.name}-ebs-csi"
  attach_aws_ebs_csi_policy = true
  aws_ebs_csi_kms_arns      = [aws_kms_key.phi.arn] # create volumes encrypted with the PHI key
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "~> 21.30"

  name               = local.name
  kubernetes_version = var.kubernetes_version

  # Public API endpoint so you can run kubectl from your laptop.
  # Lock it down with endpoint_public_access_cidrs = ["<your-ip>/32"].
  endpoint_public_access       = true
  endpoint_public_access_cidrs = var.api_allowed_cidrs

  # Envelope-encrypt Kubernetes Secrets with the PHI KMS key
  create_kms_key = false
  encryption_config = {
    provider_key_arn = aws_kms_key.phi.arn
    resources        = ["secrets"]
  }

  # Gives the IAM identity that runs `terraform apply` cluster-admin access (EKS access entries)
  enable_cluster_creator_admin_permissions = true
  authentication_mode                      = "API"

  vpc_id     = module.vpc.vpc_id
  subnet_ids = module.vpc.private_subnets

  # Control-plane logs (incl. the Kubernetes audit log) to CloudWatch, KMS-encrypted
  enabled_log_types                      = ["api", "audit", "authenticator"]
  cloudwatch_log_group_retention_in_days = var.audit_log_retention_days
  cloudwatch_log_group_kms_key_id        = aws_kms_key.phi.arn

  addons = {
    coredns    = {}
    kube-proxy = {}
    vpc-cni = {
      before_compute = true
      configuration_values = jsonencode({
        # Enforce Kubernetes NetworkPolicies (used to isolate MongoDB)
        enableNetworkPolicy = "true"
        env = {
          # More IPs per node, so small instances can run more pods
          ENABLE_PREFIX_DELEGATION = "true"
          WARM_PREFIX_TARGET       = "1"
        }
      })
    }
    # Lets pods get IAM permissions through EKS Pod Identity (no static AWS keys anywhere)
    eks-pod-identity-agent = {
      before_compute = true
    }
    # Provides the metrics API used by the HorizontalPodAutoscaler
    metrics-server = {}
    aws-ebs-csi-driver = {
      pod_identity_association = [{
        role_arn        = module.ebs_csi_pod_identity.iam_role_arn
        service_account = "ebs-csi-controller-sa"
      }]
    }
  }

  eks_managed_node_groups = {
    default = {
      name           = "${local.name}-ng"
      ami_type       = "AL2023_x86_64_STANDARD"
      instance_types = var.node_instance_types
      capacity_type  = var.node_capacity_type

      min_size     = var.node_min_size
      desired_size = var.node_desired_size
      max_size     = var.node_max_size

      labels = {
        workload = "general"
      }
    }
  }
}

# Default StorageClass: encrypted gp3
resource "kubernetes_storage_class_v1" "gp3" {
  metadata {
    name = "gp3"
    annotations = {
      "storageclass.kubernetes.io/is-default-class" = "true"
    }
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Delete"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type      = "gp3"
    encrypted = "true"
  }

  depends_on = [module.eks]
}

# StorageClass for patient data: encrypted with the PHI KMS key and tagged so
# AWS Backup picks the volume up every night. Volumes are kept if the PVC is deleted.
resource "kubernetes_storage_class_v1" "gp3_phi" {
  metadata {
    name = "gp3-phi"
  }

  storage_provisioner    = "ebs.csi.aws.com"
  reclaim_policy         = "Retain"
  volume_binding_mode    = "WaitForFirstConsumer"
  allow_volume_expansion = true

  parameters = {
    type               = "gp3"
    encrypted          = "true"
    kmsKeyId           = aws_kms_key.phi.arn
    tagSpecification_1 = "Backup=${local.name}"
    tagSpecification_2 = "DataClass=PHI"
  }

  depends_on = [module.eks]
}
