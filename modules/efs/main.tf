###############################################################################
# Module: efs
# Single-AZ EFS file system for the OpenClaw persistent workspace.
###############################################################################

resource "aws_efs_file_system" "workspace" {
  creation_token   = "${var.name_prefix}-workspace"
  performance_mode = "generalPurpose"
  throughput_mode  = "bursting"
  encrypted        = true

  lifecycle_policy {
    transition_to_ia = "AFTER_30_DAYS"
  }

  tags = { Name = "${var.name_prefix}-efs" }
}

resource "aws_efs_mount_target" "private" {
  file_system_id  = aws_efs_file_system.workspace.id
  subnet_id       = var.private_subnet_id
  security_groups = [var.efs_sg_id]
}

###############################################################################
# EFS Access Point scoped to the openclaw workspace directory
###############################################################################
resource "aws_efs_access_point" "workspace" {
  file_system_id = aws_efs_file_system.workspace.id

  posix_user {
    uid = 1500
    gid = 1500
  }

  root_directory {
    path = "/workspace"
    creation_info {
      owner_uid   = 1500
      owner_gid   = 1500
      permissions = "0750"
    }
  }

  tags = { Name = "${var.name_prefix}-efs-ap" }
}
