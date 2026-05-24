###############################################################################
# Module: iam
# EC2 Instance Role with:
#   – Secrets Manager read (scoped to the OpenClaw secret)
#   – CloudWatch Logs write
#   – SSM managed policy (for Session Manager)
###############################################################################

data "aws_iam_policy_document" "ec2_assume" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "openclaw" {
  name               = "${var.name_prefix}-role"
  assume_role_policy = data.aws_iam_policy_document.ec2_assume.json

  tags = { Name = "${var.name_prefix}-role" }
}

###############################################################################
# SSM Session Manager (shell access without SSH)
###############################################################################
resource "aws_iam_role_policy_attachment" "ssm_core" {
  role       = aws_iam_role.openclaw.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

###############################################################################
# Secrets Manager – read only the specific OpenClaw secret
###############################################################################
data "aws_iam_policy_document" "secrets_read" {
  statement {
    sid    = "ReadOpenClawSecret"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret",
    ]
    resources = var.secrets_manager_arns
  }
}

resource "aws_iam_policy" "secrets_read" {
  name   = "${var.name_prefix}-secrets-read"
  policy = data.aws_iam_policy_document.secrets_read.json
}

resource "aws_iam_role_policy_attachment" "secrets_read" {
  role       = aws_iam_role.openclaw.name
  policy_arn = aws_iam_policy.secrets_read.arn
}

###############################################################################
# CloudWatch Logs – write to the OpenClaw log group only
###############################################################################
data "aws_iam_policy_document" "cloudwatch_logs" {
  statement {
    sid    = "WriteToLogGroup"
    effect = "Allow"
    actions = [
      "logs:CreateLogGroup",
      "logs:CreateLogStream",
      "logs:PutLogEvents",
      "logs:DescribeLogStreams",
    ]
    resources = [
      var.cloudwatch_log_group_arn,
      "${var.cloudwatch_log_group_arn}:*",
    ]
  }
}

resource "aws_iam_policy" "cloudwatch_logs" {
  name   = "${var.name_prefix}-cw-logs"
  policy = data.aws_iam_policy_document.cloudwatch_logs.json
}

resource "aws_iam_role_policy_attachment" "cloudwatch_logs" {
  role       = aws_iam_role.openclaw.name
  policy_arn = aws_iam_policy.cloudwatch_logs.arn
}

###############################################################################
# Instance Profile
###############################################################################
resource "aws_iam_instance_profile" "openclaw" {
  name = "${var.name_prefix}-profile"
  role = aws_iam_role.openclaw.name
}
