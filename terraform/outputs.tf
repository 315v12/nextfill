output "account_id" {
  value = data.aws_caller_identity.current.account_id
}

output "caller_arn" {
  description = "Which IAM identity Terraform is using"
  value       = data.aws_caller_identity.current.arn
}

output "public_ip" {
  value = aws_eip.this.public_ip
}

output "ssh_command" {
  value = "ssh ubuntu@${aws_eip.this.public_ip}"
}

output "tunnel_command" {
  description = "Reach Grafana and Prometheus without exposing them publicly"
  value       = "ssh -L 3000:localhost:3000 -L 9090:localhost:9090 ubuntu@${aws_eip.this.public_ip}"
}

output "grafana_url" {
  description = "Only reachable when enable_grafana_nodeport = true"
  value = var.enable_grafana_nodeport ? "http://${aws_eip.this.public_ip}:30300" : "disabled (set enable_grafana_nodeport = true)"
}
