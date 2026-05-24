variable "name_prefix" {
  type = string
}

variable "secrets_manager_arns" {
  type = list(string)
}

variable "cloudwatch_log_group_arn" {
  type = string
}
