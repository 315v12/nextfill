#!/usr/bin/env bash
# Build the image locally, ship it to the K3s host, and roll the deployment.
#
# Run from the repo root on your LAPTOP. Requires terraform/ to be applied.
#
#   bash scripts/deploy.sh
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."
TAR=/tmp/nextfill.tar
IMAGE=nextfill:local

say() { printf '\n\033[1m▸ %s\033[0m\n' "$1"; }

IP="$(cd terraform && terraform output -raw public_ip)"
say "Target: $IP"

# podman save REFUSES to overwrite an existing archive:
#   "Error: docker-archive doesn't support modifying existing images"
# It prints that and exits non-zero, leaving the OLD tar in place — so the
# next scp ships a stale image and the deployment appears not to change.
# Removing the file first is not optional.
say "Removing stale archive"
rm -f "$TAR"

say "Building (no cache)"
if command -v podman >/dev/null 2>&1; then RUNTIME=podman; else RUNTIME=docker; fi
$RUNTIME build --no-cache -f docker/Dockerfile -t "$IMAGE" .

say "Verifying the image contains the current source"
$RUNTIME run --rm "$IMAGE" python -c "import app.providers.local" 2>/dev/null \
  && echo "  provider imports OK" \
  || echo "  note: no local provider (demo-only build)"

say "Saving and checksumming"
$RUNTIME save "$IMAGE" -o "$TAR"
LOCAL_SUM=$(sha256sum "$TAR" | awk '{print $1}')
echo "  $LOCAL_SUM"

say "Shipping"
scp "$TAR" "ubuntu@${IP}:~/nextfill.tar"

say "Verifying transfer"
REMOTE_SUM=$(ssh "ubuntu@${IP}" "sha256sum ~/nextfill.tar | awk '{print \$1}'")
echo "  $REMOTE_SUM"
[ "$LOCAL_SUM" = "$REMOTE_SUM" ] || { echo "  CHECKSUM MISMATCH — transfer failed"; exit 1; }
echo "  match"

say "Importing and rolling"
ssh "ubuntu@${IP}" bash -s <<'REMOTE'
set -e
sudo k3s ctr images rm localhost/nextfill:local 2>/dev/null || true
sudo k3s ctr images import ~/nextfill.tar
sudo k3s ctr images ls | grep nextfill
export KUBECONFIG=/home/ubuntu/.kube/config
kubectl -n nextfill rollout restart deployment/nextfill
kubectl -n nextfill rollout status deployment/nextfill --timeout=120s
kubectl -n nextfill logs -l app=nextfill --tail=15
REMOTE

say "Done"
