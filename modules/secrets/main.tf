###############################################################################
# Module: secrets
###############################################################################

resource "aws_secretsmanager_secret" "openclaw" {
  name                    = "${var.name_prefix}/openclaw-credentials"
  description             = "OpenClaw gateway credentials"
  recovery_window_in_days = 7

  tags = { Name = "${var.name_prefix}-secret" }
}

resource "aws_secretsmanager_secret_version" "openclaw" {
  secret_id = aws_secretsmanager_secret.openclaw.id

  secret_string = jsonencode({
    TELEGRAM_BOT_TOKEN       = var.telegram_bot_token
    TELEGRAM_USER_ID         = var.telegram_user_id
    LLM_API_KEYS             = var.llm_api_keys
    LLM_MODEL                = var.llm_model
    LITELLM_MODEL_NAME       = var.litellm_model_name
    LITELLM_MASTER_KEY       = var.litellm_master_key
    LITELLM_ROUTING_STRATEGY = var.litellm_routing_strategy
    LITELLM_DATABASE_URL     = var.litellm_database_url
  })
}
