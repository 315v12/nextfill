resource "aws_instance" "this" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  key_name               = aws_key_pair.this.key_name
  vpc_security_group_ids = [aws_security_group.this.id]

  root_block_device {
    volume_size = 20 # free tier allows 30GB total EBS
    volume_type = "gp3"
    encrypted   = true
  }

  # IMDSv2 only. The metadata service at 169.254.169.254 hands out temporary
  # IAM credentials. IMDSv1 answers a plain GET, so an SSRF bug in any app on
  # this host could read them. IMDSv2 requires a PUT for a session token first.
  metadata_options {
    http_tokens   = "required"
    http_endpoint = "enabled"
  }

  # Runs ONCE on first boot via cloud-init. Editing this file after the
  # instance exists does not re-run it — it forces instance replacement.
  user_data = file("${path.module}/user_data.sh")

  tags = { Name = var.project }
}

# Static public IP. Without it, stop/start gives you a new address.
# Free while attached to a RUNNING instance; billed hourly if left unattached.
resource "aws_eip" "this" {
  instance = aws_instance.this.id
  domain   = "vpc"
  tags     = { Name = "${var.project}-eip" }
}
