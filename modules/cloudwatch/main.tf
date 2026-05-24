###############################################################################
# Module: cloudwatch
###############################################################################

resource "aws_cloudwatch_log_group" "openclaw" {
  name              = "/openclaw/${var.name_prefix}"
  retention_in_days = var.log_retention_in_days

  tags = { Name = "${var.name_prefix}-log-group" }
}
