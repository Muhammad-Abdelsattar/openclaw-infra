variable "name_prefix"          { 
  type = string 
}
variable "ami_id"               { 
  type = string 
  default = "" 
}
variable "instance_type"        { 
  type = string 
  default = "t3.micro" 
}
variable "public_subnet_id"     { type = string }
variable "ec2_sg_id"            { type = string }
variable "iam_instance_profile" { type = string }
variable "efs_id"               { type = string }
variable "efs_dns_name"         { type = string }
variable "secret_arn"           { type = string }
variable "cloudwatch_log_group" { type = string }
variable "aws_region"           { type = string }
variable "key_name"             { 
  type = string 
  default = "" 
}
variable "enable_spot"          { type = bool }
