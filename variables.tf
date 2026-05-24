###############################################################################
# OpenClaw – Input Variables (Gemini + LiteLLM only)
###############################################################################

variable "aws_region" {
  description = "AWS region to deploy into."
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Deployment environment label (e.g. prod, dev)."
  type        = string
  default     = "prod"
}

variable "vpc_cidr" {
  description = "CIDR block for the VPC."
  type        = string
  default     = "10.0.0.0/16"
}

variable "availability_zone" {
  description = "Single AZ used for EC2 and the EFS mount target."
  type        = string
  default     = "us-east-1a"
}

variable "public_subnet_cidr" {
  description = "CIDR for the public subnet (hosts the NAT Gateway)."
  type        = string
  default     = "10.0.1.0/24"
}

variable "private_subnet_cidr" {
  description = "CIDR for the private subnet (hosts EC2 + EFS mount target)."
  type        = string
  default     = "10.0.10.0/24"
}

variable "instance_type" {
  description = "EC2 instance type."
  type        = string
  default     = "t3.micro"
}

variable "ami_id" {
  description = "AMI for the EC2 instance. Leave empty to auto-select latest Amazon Linux 2023 x86_64."
  type        = string
  default     = ""
}

variable "key_name" {
  description = "Optional EC2 key pair name for emergency SSH. Leave empty to disable SSH."
  type        = string
  default     = ""
}

# ── Telegram ─────────────────────────────────────────────────────────────────

variable "telegram_bot_token" {
  description = "Telegram Bot API token. Stored in Secrets Manager."
  type        = string
  sensitive   = true
}

variable "telegram_user_id" {
  description = "Your personal Telegram User ID (numbers only) to bypass manual pairing."
  type        = number
}

# ── LiteLLM / Gemini ─────────────────────────────────────────────────────────

variable "llm_api_keys" {
  description = "List of API keys for your chosen provider. LiteLLM load-balances across all of them."
  type        = list(string)
  sensitive   = true
}

variable "llm_model" {
  description = "The exact model string required by LiteLLM (e.g., 'openai/gpt-4o', 'anthropic/claude-3-opus-20240229', 'gemini/gemini-1.5-flash')."
  type        = string
}

variable "litellm_model_name" {
  description = "The model alias exposed by LiteLLM (model_name in model_list). OpenClaw will request this name."
  type        = string
  default     = "gemini-flash"
}

variable "litellm_master_key" {
  description = "LiteLLM master key (sk-...). If empty, one is auto-generated at first boot and persisted on EFS."
  type        = string
  sensitive   = true
  default     = ""
}

variable "litellm_routing_strategy" {
  description = "LiteLLM router strategy. Options: simple-shuffle, round-robin, least-busy, latency-based-routing."
  type        = string
  default     = "simple-shuffle"
}

variable "litellm_database_url" {
  description = "Optional PostgreSQL connection string for LiteLLM spend tracking / virtual keys. Leave empty to run without a database."
  type        = string
  sensitive   = true
  default     = ""
}

# ── Observability ─────────────────────────────────────────────────────────────

variable "log_retention_in_days" {
  description = "How many days to retain logs in CloudWatch."
  type        = number
  default     = 30
}
