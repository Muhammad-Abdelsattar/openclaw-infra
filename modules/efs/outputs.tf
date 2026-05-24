output "efs_id"              { value = aws_efs_file_system.workspace.id }
output "efs_dns_name"        { value = aws_efs_file_system.workspace.dns_name }
output "efs_access_point_id" { value = aws_efs_access_point.workspace.id }
output "efs_arn"             { value = aws_efs_file_system.workspace.arn }
