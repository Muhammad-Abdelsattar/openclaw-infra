###############################################################################
# Module: ec2
###############################################################################

data "aws_ami" "ubuntu" {
  count       = var.ami_id == "" ? 1 : 0
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
}

locals {
  resolved_ami = var.ami_id != "" ? var.ami_id : data.aws_ami.ubuntu[0].id
}

###############################################################################
# User-Data (Terraform template)
###############################################################################
data "template_file" "user_data" {
  template = file("${path.module}/user_data.sh.tpl")

  vars = {
    efs_dns_name         = var.efs_dns_name
    secret_arn           = var.secret_arn
    aws_region           = var.aws_region
    cloudwatch_log_group = var.cloudwatch_log_group
  }
}

###############################################################################
# EC2 Instance
###############################################################################
resource "aws_instance" "openclaw" {
  ami                         = local.resolved_ami
  instance_type               = var.instance_type
  subnet_id                   = var.public_subnet_id
  vpc_security_group_ids      = [var.ec2_sg_id]
  iam_instance_profile        = var.iam_instance_profile
  key_name                    = var.key_name != "" ? var.key_name : null
  associate_public_ip_address = true

  user_data                   = data.template_file.user_data.rendered
  user_data_replace_on_change = false

  dynamic "instance_market_options" {
    for_each = var.enable_spot ? [1] : []
    content {
      market_type = "spot"
      spot_options {
        spot_instance_type             = "persistent"
        instance_interruption_behavior = "stop"
      }
    }
  }

  root_block_device {
    volume_type           = "gp3"
    volume_size           = 20
    delete_on_termination = true
    encrypted             = true
  }

  metadata_options {
    http_tokens                 = "required"   # IMDSv2 only
    http_put_response_hop_limit = 1
    http_endpoint               = "enabled"
  }

  monitoring = true

  tags = { Name = "${var.name_prefix}-ec2" }
}
