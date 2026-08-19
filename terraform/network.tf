# Terraform uploads only the PUBLIC key. The private key never leaves your
# machine and never appears in state.
resource "aws_key_pair" "this" {
  key_name   = "${var.project}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

# A stateful virtual firewall. "Stateful" means return traffic for an allowed
# inbound connection is permitted automatically — no matching egress rule
# needed (unlike a Network ACL, which is stateless).
resource "aws_security_group" "this" {
  name        = "${var.project}-sg"
  description = "NextFill K3s host"
  vpc_id      = data.aws_vpc.default.id

  tags = { Name = "${var.project}-sg" }
}

# Rules as SEPARATE resources, not inline `ingress {}` blocks. Inline blocks
# are authoritative — Terraform deletes any rule it didn't create, including
# ones added by hand during an incident. These are additive.

resource "aws_vpc_security_group_ingress_rule" "ssh" {
  security_group_id = aws_security_group.this.id
  description       = "SSH from my IP only"
  cidr_ipv4         = var.my_ip_cidr
  from_port         = 22
  to_port           = 22
  ip_protocol       = "tcp"
}

# Optional, off by default. Grafana over plain HTTP for phone access.
resource "aws_vpc_security_group_ingress_rule" "grafana" {
  count             = var.enable_grafana_nodeport ? 1 : 0
  security_group_id = aws_security_group.this.id
  description       = "Grafana NodePort (temporary, plain HTTP)"
  cidr_ipv4         = var.my_ip_cidr
  from_port         = 30300
  to_port           = 30300
  ip_protocol       = "tcp"
}

# Deliberately NOT exposed: 6443 (kube API), 9090 (Prometheus), 8080
# (exporter). Reach those over an SSH tunnel:
#   ssh -L 9090:localhost:9090 ubuntu@<eip>

# AWS defaults to allow-all egress, but defining ANY egress rule replaces that
# default. Omit this and the instance can't reach the internet — apt and the
# K3s installer both fail.
resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.this.id
  description       = "Allow all outbound"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
