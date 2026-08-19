# NextFill — start here

Self-hosted ATM fleet monitoring on Kubernetes. This repo is the
**infrastructure**: Terraform-provisioned AWS, a single-node K3s cluster,
a Prometheus exporter, and Grafana — all reproducible from scratch in about
five minutes.

A demo data provider ships with it, so the whole stack runs end to end with no
credentials and nothing to configure. Connecting a real ATM processor is left
to the operator (see [docs/PROVIDERS.md](docs/PROVIDERS.md)).

---

## Deploy from nothing

### 0. Prerequisites

- AWS CLI configured with an **IAM user**, not root — verify with
  `aws sts get-caller-identity` and check the ARN says `:user/`
- Terraform >= 1.5
- podman or docker
- An SSH key: `ssh-keygen -t ed25519`

### 1. Bootstrap the state backend (once per AWS account)

Terraform can't store state about the bucket inside the bucket it hasn't
created yet, so this part is done by hand:

```bash
export ACCT=$(aws sts get-caller-identity --query Account --output text)
export TF_BUCKET="nextfill-tfstate-${ACCT}"

aws s3api create-bucket --bucket "$TF_BUCKET" --region us-east-1
aws s3api put-bucket-versioning --bucket "$TF_BUCKET" \
  --versioning-configuration Status=Enabled
aws s3api put-public-access-block --bucket "$TF_BUCKET" \
  --public-access-block-configuration \
  "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"

echo "Put this bucket name in terraform/versions.tf: $TF_BUCKET"
```

> **Why remote state:** durability (a lost local state file orphans running,
> billing resources), locking (concurrent applies corrupt state), and
> collaboration. Versioning is the undo button. Public access is blocked
> because **state contains secrets in plaintext** — which is also why no
> credential in this project is ever passed through a Terraform variable.

Edit `terraform/versions.tf` and set the `bucket` value.

### 2. Infrastructure

```bash
cd terraform
cp terraform.tfvars.example terraform.tfvars
# set my_ip_cidr — get it with: curl -s https://checkip.amazonaws.com
terraform init
terraform apply
```

Provisions one EC2 instance running K3s, an encrypted gp3 volume, IMDSv2
enforced, a security group scoped to your IP, and an Elastic IP.

Cloud-init takes 2–3 minutes:

```bash
ssh ubuntu@$(terraform output -raw public_ip)
kubectl get nodes      # Ready
```

### 3. Build and ship the app

From the repo root on your laptop:

```bash
bash scripts/deploy.sh
```

Builds the image, checksums it, ships it, **verifies the checksum matches on
the far side**, imports it into K3s, and rolls the deployment.

### 4. Deploy to the cluster

```bash
IP=$(cd terraform && terraform output -raw public_ip)
scp -r k8s ubuntu@$IP:~/
ssh ubuntu@$IP 'bash -s' < scripts/bootstrap-cluster.sh
```

That applies the app plus Prometheus and Grafana. The dashboard is
auto-provisioned.

### 5. See it

**Over an SSH tunnel** — nothing is exposed to the internet:

```bash
ssh -L 3000:localhost:3000 -L 9090:localhost:9090 ubuntu@$IP
# then on the instance:
kubectl -n monitoring port-forward svc/grafana 3000:3000 &
```

Browse `http://localhost:3000` → **Dashboards → NextFill**.

**From another device** (plain HTTP, your IP only, temporary):

```bash
cd terraform && terraform apply -var enable_grafana_nodeport=true
ssh ubuntu@$IP 'kubectl -n monitoring patch svc grafana \
  -p "{\"spec\":{\"type\":\"NodePort\",\"ports\":[{\"port\":3000,\"targetPort\":3000,\"nodePort\":30300}]}}"'
terraform output grafana_url
```

Close it again with `terraform apply -var enable_grafana_nodeport=false`.

### 6. Tear down

```bash
cd terraform && terraform destroy

aws ec2 describe-instances --query 'Reservations[].Instances[].[InstanceId,State.Name]' --output table
aws ec2 describe-addresses --query 'Addresses[].[PublicIp,InstanceId]' --output table
```

Both should be empty. An Elastic IP is free while attached to a **running**
instance and billed hourly once it's floating — verify it's gone.

---

## Run it locally instead

No AWS, no Kubernetes:

```bash
DEMO_START_HOURS=22 DEMO_SPEED=30 docker compose up --build
```

Podman: `bash scripts/run-podman.sh` — see [docs/PODMAN.md](docs/PODMAN.md).

---

## Connecting a real ATM portal

Every processor has a different operator portal, and whether automated access
is permitted is between you and them. So this project bundles **no processor
integrations** — see [ADR-0004](docs/adr/0004-no-bundled-providers.md).

Write one class in `app/providers/local.py` (gitignored, auto-discovered at
startup), implement `fetch()`, run with `PROVIDER=local`. The full contract,
including the fail-loud requirement, is in
[docs/PROVIDERS.md](docs/PROVIDERS.md).

---

## Layout

| Path | What |
|---|---|
| `terraform/` | EC2, security group, key pair, EIP, S3 backend, IAM |
| `k8s/` | Namespace, ConfigMap, Deployment, Service, alert rules |
| `k8s/monitoring/` | Prometheus + Grafana, dashboard auto-provisioned |
| `app/` | Flask exporter, provider interface, demo provider |
| `scripts/deploy.sh` | Build → ship → checksum-verify → roll |
| `scripts/bootstrap-cluster.sh` | Apply everything on the cluster |
| `scripts/diagnose.sh` | The troubleshooting ladder, automated |

## Docs

| Doc | For |
|---|---|
| [K8S_EXPLAINED.md](docs/K8S_EXPLAINED.md) | Every manifest, why each choice, how to debug |
| [CAPACITY.md](docs/CAPACITY.md) | The t3.micro memory ceiling — measured, not guessed |
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | Trust boundary, failure modes, scaling path |
| [SLO.md](docs/SLO.md) | SLIs, objectives, error budget policy |
| [WELL-ARCHITECTED.md](docs/WELL-ARCHITECTED.md) | Six-pillar self-review, **including known gaps** |
| [runbooks/](docs/runbooks/) | One per alert; CI fails if any alert lacks one |
| [adr/](docs/adr/) | Decision records with rejected alternatives |
