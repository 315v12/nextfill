#!/bin/bash
set -euxo pipefail
# Output lands in /var/log/cloud-init-output.log — first place to look if the
# instance boots but nothing works.

# --- Swap FIRST -------------------------------------------------------------
# A t3.micro has ~911Mi usable RAM. K3s alone wants ~512Mi, and adding
# Prometheus + Grafana exhausts it. Without swap the symptom cascade is:
# memory exhaustion -> disk thrash -> kine (SQLite etcd shim) slow queries
# -> API server request timeouts -> TLS handshake failures on kubectl.
# Creating swap BEFORE K3s starts avoids that entirely.
#
# NOTE: Kubernetes officially expects swap disabled, because the scheduler's
# memory accounting assumes it isn't there. Acceptable trade for a single-node
# learning cluster; would not be for production.
if [ ! -f /swapfile ]; then
  fallocate -l 2G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo '/swapfile none swap sw 0 0' >> /etc/fstab
  echo 'vm.swappiness=10' > /etc/sysctl.d/99-swap.conf
  sysctl -p /etc/sysctl.d/99-swap.conf
fi

apt-get update
apt-get install -y curl ca-certificates

# --- K3s --------------------------------------------------------------------
# Skip Traefik: we reach services via SSH tunnel or NodePort, and on 1GB the
# Traefik helm install job fails repeatedly and wastes memory.
mkdir -p /var/lib/rancher/k3s/server/manifests
touch /var/lib/rancher/k3s/server/manifests/traefik.yaml.skip

curl -sfL https://get.k3s.io | INSTALL_K3S_EXEC="--write-kubeconfig-mode 644 --disable traefik --disable metrics-server" sh -

# kubectl usable as the ubuntu user
mkdir -p /home/ubuntu/.kube
cp /etc/rancher/k3s/k3s.yaml /home/ubuntu/.kube/config
chown -R ubuntu:ubuntu /home/ubuntu/.kube
echo 'export KUBECONFIG=/home/ubuntu/.kube/config' >> /home/ubuntu/.bashrc

# Helm, for anyone who wants the full kube-prometheus-stack on a bigger box
curl -fsSL https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 | bash

touch /var/log/nextfill-bootstrap-complete
