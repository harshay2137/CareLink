# -----------------------------------------------------------------------------
# Cluster platform installed by Terraform (the minimum needed to bootstrap).
# Everything else (monitoring, External Secrets, the app itself) is installed by
# Argo CD from the gitops/ folder of the repo: GitOps "app of apps" pattern.
# Chart versions are pinned: bump them deliberately after checking release notes.
# -----------------------------------------------------------------------------

# --- AWS Load Balancer Controller: turns Kubernetes Ingress into an AWS ALB ---
module "lbc_pod_identity" {
  source  = "terraform-aws-modules/eks-pod-identity/aws"
  version = "~> 2.12"

  name                            = "${local.name}-lbc"
  attach_aws_lb_controller_policy = true

  associations = {
    this = {
      cluster_name    = module.eks.cluster_name
      namespace       = "kube-system"
      service_account = "aws-load-balancer-controller"
    }
  }
}

resource "helm_release" "aws_lb_controller" {
  name       = "aws-load-balancer-controller"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.7.1"
  namespace  = "kube-system"

  values = [yamlencode({
    clusterName  = module.eks.cluster_name
    region       = var.region
    vpcId        = module.vpc.vpc_id
    replicaCount = 1
    serviceAccount = {
      create = true
      name   = "aws-load-balancer-controller"
    }
  })]

  depends_on = [module.eks, module.lbc_pod_identity]
}

# --- Argo CD ------------------------------------------------------------------
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.20.9"
  namespace        = "argocd"
  create_namespace = true

  values = [yamlencode({
    global = {
      domain = "argocd.local"
    }
    configs = {
      params = {
        # TLS is not terminated in Argo CD; you reach the UI with kubectl port-forward
        "server.insecure" = true
      }
    }
    server = {
      service = { type = "ClusterIP" }
    }
    dex = { enabled = false }
  })]

  depends_on = [helm_release.aws_lb_controller]
}

# Argo CD Applications created by Terraform:
#  - root:       "app of apps", creates every Application in gitops/apps (monitoring, external-secrets, platform)
#  - carelink:   the app's Helm chart, with the AWS resource names Terraform knows injected as values
#  - fluent-bit: ships the app's logs (incl. the audit trail) to the encrypted CloudWatch log group
locals {
  argocd_sync_policy = {
    automated   = { prune = true, selfHeal = true }
    syncOptions = ["CreateNamespace=true", "SkipDryRunOnMissingResource=true"]
    retry = {
      limit   = 10
      backoff = { duration = "30s", factor = 2, maxDuration = "5m" }
    }
  }
}

resource "helm_release" "argocd_apps" {
  name       = "argocd-apps"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"
  namespace  = "argocd"

  values = [yamlencode({
    applications = {
      root = {
        namespace  = "argocd"
        project    = "default"
        finalizers = ["resources-finalizer.argocd.argoproj.io"]
        source = {
          repoURL        = var.gitops_repo_url
          targetRevision = var.gitops_revision
          path           = "gitops/apps"
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = "argocd"
        }
        syncPolicy = local.argocd_sync_policy
      }

      (var.project) = {
        namespace  = "argocd"
        project    = "default"
        finalizers = ["resources-finalizer.argocd.argoproj.io"]
        source = {
          repoURL        = var.gitops_repo_url
          targetRevision = var.gitops_revision
          path           = "helm/carelink"
          helm = {
            # Image tags still come from helm/carelink/values.yaml in Git (written by CD)
            valuesObject = {
              aws = {
                region    = var.region
                phiBucket = aws_s3_bucket.phi.bucket
              }
              backend = {
                serviceAccountName = "${var.project}-backend"
                image              = { repository = aws_ecr_repository.this["carelink-backend"].repository_url }
              }
              frontend = {
                image = { repository = aws_ecr_repository.this["carelink-frontend"].repository_url }
              }
              externalSecret = {
                remoteKey = aws_secretsmanager_secret.backend.name
              }
              ingress = {
                wafAclArn = aws_wafv2_web_acl.this.arn
              }
            }
          }
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = local.app_namespace
        }
        syncPolicy = local.argocd_sync_policy
      }

      fluent-bit = {
        namespace  = "argocd"
        project    = "default"
        finalizers = ["resources-finalizer.argocd.argoproj.io"]
        source = {
          repoURL        = "https://fluent.github.io/helm-charts"
          chart          = "fluent-bit"
          targetRevision = "0.59.0"
          helm = {
            valuesObject = {
              serviceAccount = {
                create = true
                name   = "fluent-bit" # matches the pod identity association in logging.tf
              }
              config = {
                # Only the application namespace: these logs contain the PHI audit trail
                inputs  = <<-EOT
                  [INPUT]
                      Name tail
                      Path /var/log/containers/*_${local.app_namespace}_*.log
                      multiline.parser docker, cri
                      Tag kube.*
                      Mem_Buf_Limit 5MB
                      Skip_Long_Lines On
                EOT
                filters = <<-EOT
                  [FILTER]
                      Name kubernetes
                      Match kube.*
                      Merge_Log On
                      Keep_Log Off
                      K8S-Logging.Parser On
                      K8S-Logging.Exclude On
                EOT
                outputs = <<-EOT
                  [OUTPUT]
                      Name cloudwatch_logs
                      Match kube.*
                      region ${var.region}
                      log_group_name ${aws_cloudwatch_log_group.application.name}
                      log_stream_prefix pod-
                      auto_create_group Off
                EOT
              }
            }
          }
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = "logging"
        }
        syncPolicy = local.argocd_sync_policy
      }
    }
  })]

  depends_on = [
    helm_release.argocd,
    module.external_secrets_pod_identity,
    module.backend_pod_identity,
    module.fluent_bit_pod_identity,
    kubernetes_storage_class_v1.gp3,
    kubernetes_storage_class_v1.gp3_phi,
  ]
}
