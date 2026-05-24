# OpenClaw Infrastructure

Terraform code that deploys a highly cost-efficient, production-grade **OpenClaw AI Gateway** on AWS EC2 with:

- 🔒 **Zero public exposure** — EC2 Security Group inbound (ingress) rules are completely empty; management is handled securely via AWS SSM Session Manager outbound HTTPS.
- ⚡ **EC2 Spot Instance** — Configured for persistent spot/stop behavior to reduce compute costs by up to 70%.
- 🗄 **Persistent workspace** on EFS (`/home/openclaw/.openclaw/workspace`) with lifecycle rules to transition older files to Infrequent Access (IA) automatically.
- 🔑 **All secrets** in AWS Secrets Manager
- 📋 **Hardened systemd services** with `NoNewPrivileges`, `PrivateTmp`, syscall filtering
- 📊 **CloudWatch Logs** for bootstrap, service, and LiteLLM output
- 🤖 **Telegram channel** pre-configured
- 🔀 **LiteLLM proxy sidecar** — swap LLM backends by editing one YAML file on EFS

---

## Architecture

```
Internet ──► IGW ──► EC2 (Public Subnet, EIP/NAT/Endpoints deleted) ◄── SSM Session Manager
                         (No ingress rules allowed)
                          │         │
                    [litellm.service]  ─── 127.0.0.1:4000  (OpenAI-compatible)
                    [openclaw.service] ─── 127.0.0.1:18789 (Telegram gateway)
                          │         │
                        EFS     Secrets Manager
                    (workspace)  (tokens/keys)
```

### Service startup order

```
litellm.service  ──► (health-check passes) ──► openclaw.service
```

OpenClaw calls LiteLLM's `/v1` endpoint as if it were OpenAI. LiteLLM translates to whatever backend is defined in `litellm_config.yaml` (Bedrock by default).

---

## Prerequisites

| Tool | Version |
|------|---------|
| Terraform | ≥ 1.6 |
| AWS CLI | ≥ 2.x |
| Session Manager Plugin | latest |

Install the Session Manager plugin:

```bash
# Linux (x86_64)
curl "https://s3.amazonaws.com/session-manager-downloads/plugin/latest/ubuntu_64bit/session-manager-plugin.deb" -o "session-manager-plugin.deb"
sudo dpkg -i session-manager-plugin.deb
```

---

## Quick Start

### 1. Clone and configure

```bash
cd openclaw-infra
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars – fill in your Telegram bot token
nano terraform.tfvars
```

### 2. Deploy

```bash
terraform init
terraform plan
terraform apply
```

### 3. Connect to the instance

```bash
# Terraform prints this after apply:
aws ssm start-session --target <INSTANCE_ID> --region us-east-1
```

### 4. Verify the service

```bash
# Inside the SSM session:
sudo systemctl status openclaw
sudo journalctl -u openclaw -f
```

---

## Key Files

| Path | Purpose |
|------|---------|
| `main.tf` | Root module wiring |
| `variables.tf` | All configurable inputs |
| `outputs.tf` | Instance ID, SSM command, EFS ID |
| `modules/networking/` | VPC, public subnet, IGW, public route table |
| `modules/security_groups/` | EC2 (outbound-only) and EFS (NFS-only) SGs |
| `modules/iam/` | Instance role + least-privilege policies |
| `modules/secrets/` | Secrets Manager secret |
| `modules/efs/` | EFS file system + mount target |
| `modules/cloudwatch/` | Log group |
| `modules/ec2/` | Instance + user-data bootstrap |
| `modules/ec2/user_data.sh.tpl` | Full bootstrap script |

---

## Skills

Skills are folders under the EFS workspace:

```
/home/openclaw/.openclaw/workspace/skills/
└── my-skill/
    └── SKILL.md
```

Access the skills directory via SSM:

```bash
aws ssm start-session --target <INSTANCE_ID>
# then:
sudo ls /home/openclaw/.openclaw/workspace/skills/
```

---

## Updating the Config

1. Connect via SSM
2. Edit the config: `sudo nano /home/openclaw/.openclaw/openclaw.json`
3. Restart: `sudo systemctl restart openclaw`

> ⚠️ The config file is on EFS — changes survive instance reboots.

---

## Changing the LLM Backend

The LiteLLM config lives on EFS and survives instance reboots/replacements:

```bash
# Connect via SSM, then:
sudo nano /home/openclaw/.openclaw/workspace/litellm/litellm_config.yaml
sudo systemctl restart litellm openclaw
```

Example: switch to Claude 3.5 Sonnet on Bedrock:

```yaml
model_list:
  - model_name: default
    litellm_params:
      model: bedrock/anthropic.claude-3-5-sonnet-20241022-v2:0
      aws_region_name: "us-east-1"
```

Example: switch to OpenAI GPT-4o (add the API key to Secrets Manager first):

```yaml
model_list:
  - model_name: default
    litellm_params:
      model: openai/gpt-4o
      api_key: "sk-..."
```

No Terraform re-apply needed — just edit the YAML and restart the service.

## Useful Service Commands

```bash
# LiteLLM
sudo systemctl status litellm
sudo journalctl -u litellm -f

# OpenClaw
sudo systemctl status openclaw
sudo journalctl -u openclaw -f

# Test LiteLLM directly (from inside SSM)
curl http://127.0.0.1:4000/health/readiness
```

---

## Rotating Secrets

1. Update the secret in Secrets Manager (AWS Console or CLI)
2. SSH/SSM into the instance
3. Re-run the secret retrieval and restart:

```bash
# Quick rotation helper (run as root inside SSM):
SECRET=$(aws secretsmanager get-secret-value \
  --secret-id "$(grep secret_arn /etc/openclaw-bootstrap.env | cut -d= -f2)" \
  --query SecretString --output text)
echo "$SECRET" | jq -r '{
  channels: {telegram: {enabled: true, botToken: .TELEGRAM_BOT_TOKEN}},
  llm: {provider: .LLM_PROVIDER, model: .LLM_MODEL}
}' > /home/openclaw/.openclaw/openclaw.json
chown openclaw:openclaw /home/openclaw/.openclaw/openclaw.json
chmod 600 /home/openclaw/.openclaw/openclaw.json
systemctl restart openclaw
```

---

## Terraform Outputs

| Output | Description |
|--------|-------------|
| `ec2_instance_id` | EC2 instance ID |
| `ssm_session_command` | Full `aws ssm start-session` command |
| `efs_id` | EFS file system ID |
| `efs_dns_name` | EFS DNS name |
| `secret_arn` | Secrets Manager ARN |
| `cloudwatch_log_group` | Log group name |

---

## Cost Estimate (us-east-1, ~720 h/month)

| Resource | ~Cost/month (On-Demand) | ~Cost/month (Spot - Default) |
|----------|--------------------------|------------------------------|
| t3.medium EC2 | ~$30.40 | ~$10.50 |
| NAT Gateway / EIP | **Deleted ($0)** | **Deleted ($0)** |
| VPC Endpoints | **Deleted ($0)** | **Deleted ($0)** |
| EFS (Standard) | ~$0.30/GB | ~$0.30/GB |
| EFS (Infrequent Access) | ~$0.025/GB | ~$0.025/GB |
| Secrets Manager | ~$0.40/secret | ~$0.40/secret |
| CloudWatch / Network | ~$1.00 (varies) | ~$1.00 (varies) |
| **Total Overhead** | **~$33 - $34 / month** | **~$14 - $15 / month** |

> 💡 **Cost Efficiency:** By running EC2 as a persistent Spot instance and moving to a public-subnet-only design, we eliminated the expensive fixed network overhead of the NAT Gateway, Elastic IP, and SSM VPC endpoints (saving ~$58/month).

---

## Destroying

```bash
terraform destroy
```

> ⚠️ The EFS file system will be **deleted**. Back up your workspace first.
