###############################################################################
# OpenClaw – Outputs
###############################################################################

output "ec2_instance_id" {
  description = "EC2 instance ID of the OpenClaw gateway."
  value       = module.ec2.instance_id
}

output "ssm_session_command" {
  description = "Command to open an SSM Session Manager shell into the instance."
  value       = "aws ssm start-session --target ${module.ec2.instance_id} --region ${var.aws_region}"
}

output "efs_id" {
  description = "EFS file system ID used for persistent workspace storage."
  value       = module.efs.efs_id
}

output "efs_dns_name" {
  description = "EFS DNS name (useful for manual mount commands)."
  value       = module.efs.efs_dns_name
}

output "secret_arn" {
  description = "ARN of the Secrets Manager secret containing the OpenClaw credentials."
  value       = module.secrets.secret_arn
}

output "cloudwatch_log_group" {
  description = "CloudWatch Log Group where OpenClaw writes its logs."
  value       = module.cloudwatch.log_group_name
}

output "vpc_id" {
  description = "ID of the VPC."
  value       = module.networking.vpc_id
}
