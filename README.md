# OpenClaw Infrastructure

This repository contains Terraform configuration to deploy a secure, cost-effective, production-ready **OpenClaw AI Gateway** on AWS EC2.

## Key Features

- **Zero Public Exposure** — No inbound security group rules. Safe, secure connection via AWS SSM Session Manager.
- **Highly Cost-Efficient** — Utilizes an EC2 Spot Instance (saving up to 70%) and a public-subnet-only VPC to avoid expensive NAT Gateway and VPC Endpoint fees (~$15/month total).
- **Persistent Workspace** — Durable storage via Amazon EFS for configurations, custom skills, and logs that survives EC2 rebuilds.
- **LiteLLM Sidecar** — Multi-provider load balancing and fallback pre-configured out-of-the-box.

---

## Architecture

```
Internet ──► IGW ──► EC2 (No ingress allowed) ◄── SSM Session Manager
                       │          │
                 [LiteLLM]    [OpenClaw]
                 (Port 4000)  (Port 18789)
                       │          │
                     EFS      Secrets Manager
```

---

## Quick Start

### 1. Prerequisites
Ensure you have the following installed and configured:
- Terraform (>= 1.6)
- AWS CLI (configured with your credentials)
- AWS Session Manager Plugin (for secure instance access)

### 2. Configure Environment
Clone the repository, copy the example variables file, and populate your values (especially your Telegram bot token and user ID):

```bash
cp terraform.tfvars.example terraform.tfvars
nano terraform.tfvars
```

### 3. Deploy
Initialize Terraform and apply the configuration to create the infrastructure:

```bash
terraform init
terraform apply
```

On success, Terraform will output the command to connect to your instance.

### 4. Connect and Verify
Connect to your secure instance using AWS SSM Session Manager:

```bash
# Run the command from Terraform outputs:
aws ssm start-session --target <INSTANCE_ID> --region <REGION>
```

Once inside, verify that the services are running:

```bash
# Check service status
sudo systemctl status openclaw
sudo systemctl status litellm

# View real-time logs
sudo journalctl -u openclaw -f
```

---

## Configuration and Management

Both the OpenClaw configuration and LiteLLM configurations live on the persistent EFS mount. Any changes you make will survive EC2 instance reboots and replacements.

### Changing the LLM Backend (LiteLLM)
To swap out models or providers, connect via SSM, edit the config, and restart the services:

```bash
sudo nano /home/openclaw/.openclaw/workspace/litellm/litellm_config.yaml
sudo systemctl restart litellm openclaw
```

**Example (Claude 3.5 Sonnet on Bedrock):**
```yaml
model_list:
  - model_name: default
    litellm_params:
      model: bedrock/anthropic.claude-3-5-sonnet-20241022-v2:0
      aws_region_name: "us-east-1"
```

**Example (OpenAI GPT-4o):**
```yaml
model_list:
  - model_name: default
    litellm_params:
      model: openai/gpt-4o
      api_key: "sk-..."
```

### Adding Custom Skills
Place your custom skills in the EFS workspace directory:
```bash
/home/openclaw/.openclaw/workspace/skills/<your-skill-name>/SKILL.md
```

### Restarting Services
```bash
# Restart LiteLLM (LLM Router)
sudo systemctl restart litellm

# Restart OpenClaw (Telegram Gateway)
sudo systemctl restart openclaw
```

---

## Tear Down

To delete all deployed resources:

```bash
terraform destroy
```

Warning: This will delete the EFS file system and all persistent data. Back up your workspace before running this command if you want to keep your data.
