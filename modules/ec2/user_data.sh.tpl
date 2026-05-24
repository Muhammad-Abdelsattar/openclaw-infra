#!/usr/bin/env bash
###############################################################################
# OpenClaw EC2 Bootstrap (Finalized & Properly Ordered)
###############################################################################
set -euo pipefail

LOG_FILE="/var/log/openclaw-bootstrap.log"
exec > >(tee -a "$LOG_FILE") 2>&1
echo "=== OpenClaw bootstrap starting at $(date -u) ==="

info()  { echo "[INFO]  $*"; }
warn()  { echo "[WARN]  $*"; }
error() { echo "[ERROR] $*" >&2; exit 1; }

retry() {
  local retries=5; local delay=10; local count=0
  until "$@"; do
    local exit_code=$?
    count=$((count + 1))
    if [ $count -lt $retries ]; then
      warn "Command failed (exit $exit_code). Retrying in $delay seconds... ($*)"
      sleep $delay
    else
      error "Command failed after $retries attempts: $*"
    fi
  done
}

export DEBIAN_FRONTEND=noninteractive

###############################################################################
# 1. System packages & Swap
###############################################################################
info "Waiting for Ubuntu's background apt-get (unattended-upgrades) to release locks..."
while fuser /var/lib/dpkg/lock-frontend >/dev/null 2>&1; do sleep 5; done
while fuser /var/lib/dpkg/lock >/dev/null 2>&1; do sleep 5; done

info "Enabling 'universe' repository and updating apt cache..."
# We do NOT delete the pre-packaged apt lists in /var/lib/apt/lists/* to avoid breaking package lookup
# if there is a transient DNS/network delay at startup.
retry apt-get update -y
retry apt-get install -y software-properties-common --quiet
retry add-apt-repository universe -y

info "Installing system dependencies..."
retry apt-get install -y jq python3 python3-pip python3-venv git nfs-common wget curl unzip --quiet

info "Installing official AWS CLI v2..."
curl -s "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
unzip -q awscliv2.zip
./aws/install
rm -rf aws awscliv2.zip

if [ ! -f /swapfile ]; then
  info "Configuring 1GB swap..."
  fallocate -l 1G /swapfile
  chmod 600 /swapfile
  mkswap /swapfile
  swapon /swapfile
  echo "/swapfile none swap sw 0 0" >> /etc/fstab
fi

###############################################################################
# 2. CloudWatch Agent
###############################################################################
info "Installing CloudWatch Agent..."
install_cw() {
  wget -q https://s3.amazonaws.com/amazoncloudwatch-agent/ubuntu/amd64/latest/amazon-cloudwatch-agent.deb
  dpkg -i amazon-cloudwatch-agent.deb
  rm -f amazon-cloudwatch-agent.deb
}
retry install_cw

###############################################################################
# 3. Node.js 22.x & OpenClaw
###############################################################################
info "Installing Node.js 22.x..."
install_node() {
  curl -fsSL https://deb.nodesource.com/setup_22.x | bash -
  apt-get install -y nodejs --quiet
}
retry install_node

info "Installing OpenClaw..."
retry npm install -g openclaw@latest
info "OpenClaw installed at $(which openclaw)"

###############################################################################
# 4. LiteLLM proxy
###############################################################################
info "Installing LiteLLM proxy..."
python3 -m venv /opt/litellm-venv
retry /opt/litellm-venv/bin/pip install --upgrade pip --quiet
retry /opt/litellm-venv/bin/pip install --quiet 'litellm[proxy]'
LITELLM_BIN="/opt/litellm-venv/bin/litellm"

###############################################################################
# 5. System user
###############################################################################
info "Creating system user 'openclaw'..."
if ! id openclaw &>/dev/null; then
  useradd --system --create-home --home-dir /home/openclaw \
    --shell /usr/sbin/nologin --comment "OpenClaw service account" openclaw
fi

###############################################################################
# 6. EFS mount (Standard NFSv4.1)
###############################################################################
WORKSPACE_DIR="/home/openclaw/.openclaw/workspace"
EFS_DNS="${efs_dns_name}"

mkdir -p "$WORKSPACE_DIR"

if ! grep -qF "$WORKSPACE_DIR" /etc/fstab; then
  echo "$${EFS_DNS}:/ $${WORKSPACE_DIR} nfs4 nfsvers=4.1,rsize=1048576,wsize=1048576,hard,timeo=600,retrans=2,noresvport,_netdev 0 0" >> /etc/fstab
fi

info "Waiting for EFS DNS ($${EFS_DNS}) to propagate..."
MOUNT_RETRIES=15
MOUNT_COUNT=0
until mount -t nfs4 -o nfsvers=4.1,rsize=1048576,wsize=1048576,hard,timeo=600,retrans=2,noresvport "$${EFS_DNS}:/" "$WORKSPACE_DIR"; do
  MOUNT_COUNT=$((MOUNT_COUNT + 1))
  if [ $MOUNT_COUNT -ge $MOUNT_RETRIES ]; then
    error "EFS mount failed after $MOUNT_RETRIES attempts."
  fi
  info "DNS not resolvable yet. Retrying in 20s... ($MOUNT_COUNT/$MOUNT_RETRIES)"
  sleep 20
done

mkdir -p "$WORKSPACE_DIR/skills" "$WORKSPACE_DIR/litellm"
info "EFS mounted successfully."

###############################################################################
# 7. Retrieve secrets
###############################################################################
OPENCLAW_HOME="/home/openclaw/.openclaw"
SECRET_ARN="${secret_arn}"
REGION="${aws_region}"

info "Reading secrets from Secrets Manager..."
SECRET_JSON=""
for i in {1..10}; do
  if SECRET_JSON=$(aws secretsmanager get-secret-value \
      --secret-id "$SECRET_ARN" --region "$REGION" \
      --query SecretString --output text); then
    break
  fi
  warn "IAM role not ready yet. Retrying in 10s... ($i/10)"
  sleep 10
done

[[ -z "$SECRET_JSON" ]] && error "Failed to retrieve secrets from Secrets Manager."

TELEGRAM_BOT_TOKEN=$(echo "$SECRET_JSON" | jq -r '.TELEGRAM_BOT_TOKEN')
TELEGRAM_USER_ID=$(echo "$SECRET_JSON"   | jq -r '.TELEGRAM_USER_ID')
LLM_KEYS_JSON=$(echo "$SECRET_JSON"   | jq -c '.LLM_API_KEYS // []')
LLM_MODEL=$(echo "$SECRET_JSON"       | jq -r '.LLM_MODEL             // "gemini/gemini-3-flash-preview"')
LITELLM_MODEL_NAME=$(echo "$SECRET_JSON" | jq -r '.LITELLM_MODEL_NAME       // "gemini-flash"')
LITELLM_ROUTING=$(echo "$SECRET_JSON"    | jq -r '.LITELLM_ROUTING_STRATEGY // "simple-shuffle"')
LITELLM_DB_URL=$(echo "$SECRET_JSON"     | jq -r '.LITELLM_DATABASE_URL     // ""')
LITELLM_MASTER_KEY=$(echo "$SECRET_JSON" | jq -r '.LITELLM_MASTER_KEY       // ""')

LLM_KEY_COUNT=$(echo "$LLM_KEYS_JSON" | jq 'length')

###############################################################################
# 8. LiteLLM master key & config
###############################################################################
KEY_FILE="$WORKSPACE_DIR/litellm/.litellm_master_key"

if [[ -n "$LITELLM_MASTER_KEY" && "$LITELLM_MASTER_KEY" != "null" ]]; then
  info "Using LITELLM_MASTER_KEY from Secrets Manager."
elif [[ -f "$KEY_FILE" ]]; then
  LITELLM_MASTER_KEY=$(cat "$KEY_FILE")
  info "Loaded existing LiteLLM master key from EFS."
else
  LITELLM_MASTER_KEY="sk-$(openssl rand -hex 24)"
  echo "$LITELLM_MASTER_KEY" > "$KEY_FILE"
  chmod 600 "$KEY_FILE"
  info "Generated new LiteLLM master key and stored on EFS."
fi

LITELLM_CONFIG="$WORKSPACE_DIR/litellm/litellm_config.yaml"

if [[ ! -f "$LITELLM_CONFIG" ]]; then
  info "Writing litellm_config.yaml ($${LLM_KEY_COUNT} key(s))..."

  MODEL_LIST=""
  for i in $(seq 0 $(( LLM_KEY_COUNT - 1 ))); do
    KEY=$(echo "$LLM_KEYS_JSON" | jq -r ".[$${i}]")
    KEY_ID="$${LITELLM_MODEL_NAME}-key-$(( i + 1 ))"
    MODEL_LIST+="- model_name: $${LITELLM_MODEL_NAME}
  litellm_params:
    model: $${LLM_MODEL}
    api_key: \"$${KEY}\"
  model_info:
    id: $${KEY_ID}
"
  done

  if [[ -n "$LITELLM_DB_URL" && "$LITELLM_DB_URL" != "null" ]]; then
    DB_LINE="  database_url: \"$${LITELLM_DB_URL}\""
  else
    DB_LINE="  # database_url: \"postgresql://user:pass@host:5432/litellm\""
  fi

  cat > "$LITELLM_CONFIG" <<YAML
model_list:
$${MODEL_LIST}
router_settings:
  routing_strategy: $${LITELLM_ROUTING}
general_settings:
  master_key: "__MASTER_KEY__"
$${DB_LINE}
YAML

  sed -i "s|__MASTER_KEY__|$${LITELLM_MASTER_KEY}|g" "$LITELLM_CONFIG"
  chmod 600 "$LITELLM_CONFIG"
else
  info "litellm_config.yaml already exists on EFS — preserving edits."
  sed -i "s|master_key:.*|master_key: \"$${LITELLM_MASTER_KEY}\"|" "$LITELLM_CONFIG"
fi

chown -R openclaw:openclaw /home/openclaw/.openclaw

###############################################################################
# 9. CloudWatch Log Dirs & Configuration
###############################################################################
mkdir -p /var/log/litellm /var/log/openclaw
chown openclaw:openclaw /var/log/litellm /var/log/openclaw

CW_LOG_GROUP="${cloudwatch_log_group}"
CW_DIR="/opt/aws/amazon-cloudwatch-agent/etc"
mkdir -p "$CW_DIR"

cat > "$CW_DIR/amazon-cloudwatch-agent.json" <<CW
{
  "logs": {
    "logs_collected": {
      "files": {
        "collect_list": [
          { "file_path": "/var/log/openclaw-bootstrap.log", "log_group_name": "$CW_LOG_GROUP", "log_stream_name": "{instance_id}/bootstrap", "timezone": "UTC" },
          { "file_path": "/var/log/litellm/litellm.log", "log_group_name": "$CW_LOG_GROUP", "log_stream_name": "{instance_id}/litellm", "timezone": "UTC" },
          { "file_path": "/var/log/openclaw/openclaw.log", "log_group_name": "$CW_LOG_GROUP", "log_stream_name": "{instance_id}/service", "timezone": "UTC" }
        ]
      }
    }
  }
}
CW

/opt/aws/amazon-cloudwatch-agent/bin/amazon-cloudwatch-agent-ctl \
  -a fetch-config -m ec2 -c "file:$CW_DIR/amazon-cloudwatch-agent.json" -s || warn "CloudWatch agent config failed."

###############################################################################
# 10. Write & Start systemd – litellm.service
###############################################################################
info "Creating litellm.service..."
LITELLM_BIN_PATH="/opt/litellm-venv/bin/litellm"
LITELLM_CONFIG_PATH="/home/openclaw/.openclaw/workspace/litellm/litellm_config.yaml"

cat > /etc/systemd/system/litellm.service <<SERVICE
[Unit]
Description=LiteLLM Proxy
After=network-online.target

[Service]
Type=simple
User=openclaw
Group=openclaw
ExecStart=$${LITELLM_BIN_PATH} --config $${LITELLM_CONFIG_PATH} --port 4000 --host 127.0.0.1
Restart=always
RestartSec=15
StandardOutput=append:/var/log/litellm/litellm.log
StandardError=append:/var/log/litellm/litellm.log
Environment=HOME=/home/openclaw

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=read-only
ReadWritePaths=/home/openclaw/.openclaw /var/log/litellm /tmp
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
LockPersonality=true
MemoryDenyWriteExecute=false
SystemCallFilter=@system-service
SystemCallErrorNumber=EPERM

[Install]
WantedBy=multi-user.target
SERVICE

systemctl daemon-reload
systemctl enable litellm.service
systemctl start litellm.service

info "Waiting for LiteLLM to be ready before onboarding OpenClaw..."
for i in $(seq 1 30); do
  if curl -m 2 -sf http://127.0.0.1:4000/health/readiness &>/dev/null; then
    info "LiteLLM is running!"
    break
  fi
  sleep 3
  if [ $i -eq 30 ]; then error "LiteLLM failed to start. Cannot proceed with OpenClaw."; fi
done

###############################################################################
# 11. Initialize OpenClaw (Now safe since LiteLLM is running!)
###############################################################################
mkdir -p "/home/openclaw/.openclaw"
chown -R openclaw:openclaw "/home/openclaw/.openclaw"

info "Running official openclaw onboard..."
sudo -u openclaw -H env LITELLM_MASTER_KEY="$LITELLM_MASTER_KEY" LITELLM_MODEL_NAME="$LITELLM_MODEL_NAME" HOME=/home/openclaw bash -c '
  openclaw onboard --non-interactive --accept-risk \
    --auth-choice litellm-api-key \
    --litellm-api-key "$LITELLM_MASTER_KEY" \
    --custom-base-url "http://127.0.0.1:4000/v1" \
    --skip-channels --skip-skills --skip-health
  openclaw models set "litellm/$LITELLM_MODEL_NAME"
'

info "Injecting Telegram auto-pairing..."
jq --arg token "$TELEGRAM_BOT_TOKEN" \
   --arg userId "$TELEGRAM_USER_ID" \
   --arg model "$LITELLM_MODEL_NAME" \
   '.channels.telegram = {
      "enabled": true, 
      "botToken": $token, 
      "dmPolicy": "allowlist", 
      "allowFrom": [$userId]
    }' "/home/openclaw/.openclaw/openclaw.json" > /tmp/oc.json
mv /tmp/oc.json "/home/openclaw/.openclaw/openclaw.json"

chmod 600 "/home/openclaw/.openclaw/openclaw.json"
chown openclaw:openclaw "/home/openclaw/.openclaw/openclaw.json"

unset TELEGRAM_BOT_TOKEN LITELLM_MASTER_KEY SECRET_JSON LLM_KEYS_JSON LITELLM_DB_URL

###############################################################################
# 12. Write & Start systemd – openclaw.service
###############################################################################
info "Creating openclaw.service..."
OPENCLAW_BIN_PATH=$(which openclaw)

cat > /etc/systemd/system/openclaw.service <<SERVICE
[Unit]
Description=OpenClaw AI Gateway
After=network-online.target litellm.service
Requires=litellm.service

[Service]
Type=simple
User=openclaw
Group=openclaw
ExecStartPre=/bin/sh -c 'until curl -m 2 -sf http://127.0.0.1:4000/health/readiness; do sleep 2; done'
ExecStart=$${OPENCLAW_BIN_PATH} gateway --port 18789
Restart=always
RestartSec=10
StandardOutput=append:/var/log/openclaw/openclaw.log
StandardError=append:/var/log/openclaw/openclaw.log
Environment=NODE_ENV=production
Environment=HOME=/home/openclaw

NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=strict
ProtectHome=read-only
ReadWritePaths=/home/openclaw/.openclaw /var/log/openclaw
ProtectKernelTunables=true
ProtectKernelModules=true
ProtectControlGroups=true
RestrictAddressFamilies=AF_INET AF_INET6 AF_UNIX
RestrictNamespaces=true
LockPersonality=true
MemoryDenyWriteExecute=false
SystemCallFilter=@system-service
SystemCallErrorNumber=EPERM

[Install]
WantedBy=multi-user.target
SERVICE

systemctl enable openclaw.service
systemctl start openclaw.service

echo "=== Bootstrap complete at $(date -u) ==="
