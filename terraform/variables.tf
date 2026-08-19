variable "aws_region" {
  description = "AWS region to deploy into"
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Name prefix for all resources"
  type        = string
  default     = "nextfill"
}

variable "instance_type" {
  description = <<-EOT
    EC2 instance type. t3.micro is free-tier eligible and is what this was
    built and tested on — but see docs/CAPACITY.md: 1GB RAM required swap to
    run K3s plus a trimmed monitoring stack. t3.small (2GB, ~$15/mo, NOT free
    tier) is what the workload actually wants.
  EOT
  type        = string
  default     = "t3.micro"
}

variable "my_ip_cidr" {
  description = "Your public IP in CIDR form, e.g. 203.0.113.10/32"
  type        = string

  validation {
    condition     = can(cidrhost(var.my_ip_cidr, 0))
    error_message = "Must be valid CIDR notation, e.g. 203.0.113.10/32"
  }

  validation {
    condition     = var.my_ip_cidr != "0.0.0.0/0"
    error_message = "Refusing 0.0.0.0/0 — this host holds ATM portal credentials."
  }
}

variable "ssh_public_key_path" {
  description = "Path to your SSH public key"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

variable "enable_grafana_nodeport" {
  description = <<-EOT
    Open port 30300 to my_ip_cidr so Grafana is reachable from a phone or
    another device on the same network. Plain HTTP — turn it off when done.
  EOT
  type    = bool
  default = false
}
