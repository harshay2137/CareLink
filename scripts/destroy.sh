#!/usr/bin/env bash
# Tears everything down in the right order so nothing is left running (and billing).
# The ALB and the EBS volumes are created by Kubernetes, not Terraform, so they must
# be deleted from inside the cluster first or `terraform destroy` gets stuck on the VPC.
set -euo pipefail
cd "$(dirname "$0")/../infra/terraform"

CLUSTER=$(terraform output -raw cluster_name)
REGION=$(terraform output -raw region)
aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER" >/dev/null

echo "WARNING: this deletes the cluster AND all patient data (database volume, images, backups)."
read -r -p "Type the cluster name ($CLUSTER) to continue: " CONFIRM
[ "$CONFIRM" = "$CLUSTER" ] || { echo "Aborted."; exit 1; }

echo "1/5 Deleting Argo CD apps (removes the ALB and the PVCs)..."
kubectl -n argocd delete applications --all --wait=true --timeout=10m || true

echo "2/5 Making sure no Ingress, PVC or PV is left..."
kubectl delete ingress --all -A --timeout=5m || true
kubectl delete pvc --all -A --timeout=5m || true
kubectl delete pv --all --timeout=5m || true

echo "3/5 Waiting 60s for AWS to release the load balancer..."
sleep 60

# The patient database volume uses reclaimPolicy: Retain, so it survives PVC deletion.
echo "4/5 Deleting retained patient-data EBS volumes tagged Backup=$CLUSTER..."
for VOL in $(aws ec2 describe-volumes --region "$REGION" \
    --filters "Name=tag:Backup,Values=$CLUSTER" "Name=status,Values=available" \
    --query 'Volumes[].VolumeId' --output text); do
  echo "  deleting $VOL"; aws ec2 delete-volume --region "$REGION" --volume-id "$VOL"
done

echo "5/5 terraform destroy..."
terraform destroy -auto-approve

echo "Done. Only the Terraform state bucket (infra/bootstrap) is left; it costs almost nothing."
