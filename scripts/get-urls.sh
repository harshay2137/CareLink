#!/usr/bin/env bash
# Prints the app URL and the commands/passwords for Argo CD and Grafana.
set -euo pipefail
echo "CareLink:  http://$(kubectl -n carelink get ingress carelink -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
echo
echo "Argo CD:   kubectl -n argocd port-forward svc/argocd-server 8081:80   -> http://localhost:8081"
echo "           user: admin  password: $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
echo
echo "Grafana:   kubectl -n monitoring port-forward svc/monitoring-grafana 3000:80   -> http://localhost:3000"
echo "           user: admin  password: $(kubectl -n monitoring get secret monitoring-grafana -o jsonpath='{.data.admin-password}' | base64 -d)"
