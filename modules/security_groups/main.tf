###############################################################################
# Module: security_groups
###############################################################################

###############################################################################
# EC2 Security Group
# - No inbound SSH (use SSM instead)
# - All outbound allowed (NAT GW handles the actual routing)
###############################################################################
resource "aws_security_group" "ec2" {
  name        = "${var.name_prefix}-sg-ec2"
  description = "OpenClaw EC2 - outbound only; access via SSM"
  vpc_id      = var.vpc_id

  # No ingress rules → SSM access is handled via VPC Interface Endpoints.
  # Emergency SSH: uncomment and supply a key_name variable.
  # ingress {
  #   from_port   = 22
  #   to_port     = 22
  #   protocol    = "tcp"
  #   cidr_blocks = ["YOUR_IP/32"]
  #   description = "Emergency SSH from known IP"
  # }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
    description = "Allow all outbound"
  }

  tags = { Name = "${var.name_prefix}-sg-ec2" }
}

###############################################################################
# EFS Security Group
# - Only allow NFS (2049) from the EC2 SG
###############################################################################
resource "aws_security_group" "efs" {
  name        = "${var.name_prefix}-sg-efs"
  description = "OpenClaw EFS - NFS from EC2 only"
  vpc_id      = var.vpc_id

  ingress {
    from_port       = 2049
    to_port         = 2049
    protocol        = "tcp"
    security_groups = [aws_security_group.ec2.id]
    description     = "NFS from EC2"
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = { Name = "${var.name_prefix}-sg-efs" }
}
