output "secret_arn"  { value = aws_secretsmanager_secret.openclaw.arn }
output "secret_name" { value = aws_secretsmanager_secret.openclaw.name }
