###############################################################################
# OpenClaw Infrastructure – Root Module
###############################################################################

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.50"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = "openclaw"
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

resource "random_id" "suffix" {
  byte_length = 4
}

locals {
  name_prefix = "openclaw-${var.environment}-${random_id.suffix.hex}"
}

###############################################################################
# Networking
###############################################################################
module "networking" {
  source = "./modules/networking"

  name_prefix         = local.name_prefix
  vpc_cidr            = var.vpc_cidr
  availability_zone   = var.availability_zone
  public_subnet_cidr  = var.public_subnet_cidr
  private_subnet_cidr = var.private_subnet_cidr
  aws_region          = var.aws_region
}

###############################################################################
# Security Groups
###############################################################################
module "security_groups" {
  source = "./modules/security_groups"

  name_prefix = local.name_prefix
  vpc_id      = module.networking.vpc_id
}

###############################################################################
# IAM
###############################################################################
module "iam" {
  source = "./modules/iam"

  name_prefix              = local.name_prefix
  secrets_manager_arns     = [module.secrets.secret_arn]
  cloudwatch_log_group_arn = module.cloudwatch.log_group_arn
}

###############################################################################
# Secrets Manager
###############################################################################
module "secrets" {
  source = "./modules/secrets"

  name_prefix              = local.name_prefix
  telegram_bot_token       = var.telegram_bot_token
  telegram_user_id         = var.telegram_user_id
  llm_api_keys             = var.llm_api_keys
  llm_model                = var.llm_model
  litellm_model_name       = var.litellm_model_name
  litellm_master_key       = var.litellm_master_key
  litellm_routing_strategy = var.litellm_routing_strategy
  litellm_database_url     = var.litellm_database_url
}

###############################################################################
# EFS
###############################################################################
module "efs" {
  source = "./modules/efs"

  name_prefix       = local.name_prefix
  private_subnet_id = module.networking.private_subnet_id
  efs_sg_id         = module.security_groups.efs_sg_id
}

###############################################################################
# CloudWatch
###############################################################################
module "cloudwatch" {
  source = "./modules/cloudwatch"

  name_prefix           = local.name_prefix
  log_retention_in_days = var.log_retention_in_days
}

###############################################################################
# EC2
###############################################################################
module "ec2" {
  source = "./modules/ec2"

  name_prefix          = local.name_prefix
  ami_id               = var.ami_id
  instance_type        = var.instance_type
  private_subnet_id    = module.networking.private_subnet_id
  ec2_sg_id            = module.security_groups.ec2_sg_id
  iam_instance_profile = module.iam.instance_profile_name
  efs_id               = module.efs.efs_id
  efs_dns_name         = module.efs.efs_dns_name
  secret_arn           = module.secrets.secret_arn
  cloudwatch_log_group = module.cloudwatch.log_group_name
  aws_region           = var.aws_region
  key_name             = var.key_name
}

###############################################################################
# Data sources
###############################################################################
data "aws_caller_identity" "current" {}
