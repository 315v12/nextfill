#!/usr/bin/env bash
# Deploy NextFill + Prometheus + Grafana onto the K3s host.
# Run this ON THE INSTANCE after `terraform apply` and scripts/deploy.sh.
set -euo pipefail
export KUBECONFIG=${KUBECONFIG:-/home/ubuntu/.kube/config}

say() { printf '\n\033[1m▸ %s\033[0m\n' "$1"; }

say "Cluster"
kubectl get nodes

say "NextFill"
kubectl apply -f ~/k8s/namespace.yaml
kubectl apply -f ~/k8s/configmap.yaml
kubectl apply -f ~/k8s/deployment.yaml
kubectl apply -f ~/k8s/service.yaml

say "Monitoring (Prometheus + Grafana)"
kubectl apply -f ~/k8s/monitoring/monitoring.yaml

say "Waiting for rollouts"
kubectl -n nextfill   rollout status deployment/nextfill   --timeout=180s
kubectl -n monitoring rollout status deployment/prometheus --timeout=180s
kubectl -n monitoring rollout status deployment/grafana    --timeout=180s

say "Status"
kubectl -n nextfill   get pods,svc,endpoints
kubectl -n monitoring get pods,svc

say "Next"
cat <<'TXT'
  Reach the UIs over an SSH tunnel from your laptop:
    ssh -L 3000:localhost:3000 -L 9090:localhost:9090 ubuntu@<eip>
  then on the instance:
    kubectl -n monitoring port-forward svc/grafana 3000:3000 &
    kubectl -n monitoring port-forward svc/prometheus 9090:9090 &

  Or expose Grafana on a NodePort for phone access:
    terraform apply -var enable_grafana_nodeport=true      # on your laptop
    kubectl -n monitoring patch svc grafana \
      -p '{"spec":{"type":"NodePort","ports":[{"port":3000,"targetPort":3000,"nodePort":30300}]}}'
    open http://<eip>:30300

  Import the dashboard: Grafana > Dashboards > New > Import,
  paste grafana/dashboards/nextfill-atm.json
TXT
