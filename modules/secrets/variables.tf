variable "name_prefix" {
  type = string
}

variable "telegram_bot_token" {
  type      = string
  sensitive = true
}

variable "telegram_user_id" {
  type = number
}

variable "llm_api_keys" {
  type      = list(string)
  sensitive = true
}

variable "llm_model" {
  type    = string
  default = "gemini/gemini-2.5-flash-preview"
}

variable "litellm_model_name" {
  type    = string
  default = "gemini-flash"
}

variable "litellm_master_key" {
  type      = string
  sensitive = true
  default   = ""
}

variable "litellm_routing_strategy" {
  type    = string
  default = "simple-shuffle"
}

variable "litellm_database_url" {
  type      = string
  sensitive = true
  default   = ""
}
