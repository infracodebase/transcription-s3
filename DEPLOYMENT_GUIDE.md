# Deployment Guide - Secure Transcript Ingestion Layer

Complete step-by-step guide for deploying the HIPAA-aligned transcript storage infrastructure.

## Prerequisites Checklist

Before starting, ensure you have:

- [ ] AWS account with administrative access
- [ ] Terraform >= 1.13.0 installed ([Download](https://www.terraform.io/downloads))
- [ ] AWS CLI v2 configured with credentials ([Setup Guide](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html))
- [ ] External AI provider's AWS Account ID (12 digits)
- [ ] Access to generate and store secrets securely

### Verify Prerequisites

```bash
# Check Terraform version
terraform version
# Expected: Terraform v1.13.0 or higher

# Check AWS CLI version
aws --version
# Expected: aws-cli/2.x.x

# Verify AWS credentials are configured
aws sts get-caller-identity
# Should return your account details without errors
```

## Step 1: Generate External ID

The External ID is a critical security control that prevents the [confused deputy problem](https://docs.aws.amazon.com/IAM/latest/UserGuide/confused-deputy.html).

**Generate a secure External ID (minimum 32 characters):**

```bash
# Option 1: Using OpenSSL (recommended)
openssl rand -hex 32

# Option 2: Using UUID (concatenate 2-3 UUIDs)
uuidgen && uuidgen && uuidgen

# Option 3: Using Python
python3 -c "import secrets; print(secrets.token_hex(32))"
```

**Example output:**
```
7a8f4e2b9c1d6a3f8e5b7c9d2a4f6e8b9c1d3a5f7e9b2c4d6a8f1e3b5c7d9a2f
```

**⚠️ IMPORTANT:**
- Store this value securely (use AWS Secrets Manager or your organization's vault)
- Never commit this to version control
- Share it only with the external AI provider through a secure channel

## Step 2: Project Setup

```bash
# Clone or navigate to your project directory
mkdir healthcare-ai-infrastructure
cd healthcare-ai-infrastructure

# Copy all Terraform files to this directory
# (main.tf, variables.tf, outputs.tf, etc.)

# Verify files are present
ls -la
# Should show: main.tf, variables.tf, outputs.tf, terraform.tfvars.example, README.md, .gitignore
```

## Step 3: Configure Variables

```bash
# Copy the example variables file
cp terraform.tfvars.example terraform.tfvars

# Edit with your preferred editor
nano terraform.tfvars  # or vim, code, etc.
```

**Minimum required configuration:**

```hcl
# terraform.tfvars
environment         = "dev"                                              # Change to staging/prod as needed
external_account_id = "123456789012"                                     # AI provider's AWS account
external_id         = "7a8f4e2b9c1d6a3f8e5b7c9d2a4f6e8b..."             # Generated in Step 1
aws_region          = "us-east-1"                                        # Your preferred region
```

**Production configuration example:**

```hcl
# terraform.tfvars (PRODUCTION)
environment         = "prod"
external_account_id = "123456789012"
external_id         = "YOUR_SECURE_EXTERNAL_ID_HERE"
aws_region          = "us-east-1"

# Enable enhanced security
enable_kms              = true
enable_bucket_logging   = true
logging_bucket_name     = "my-org-logging-bucket-prod"  # Must create separately

# Cost optimization
lifecycle_ia_days      = 30
lifecycle_glacier_days = 90

# Compliance tags
tags = {
  Owner          = "Healthcare-AI-Team"
  CostCenter     = "Engineering"
  Compliance     = "HIPAA-SOC2"
  Environment    = "Production"
  DataRetention  = "7-Years"
}
```

## Step 4: Create Logging Bucket (Optional)

If you set `enable_bucket_logging = true`, create a logging bucket first:

```bash
# Create logging bucket
aws s3 mb s3://my-org-logging-bucket-prod --region us-east-1

# Enable versioning on logging bucket
aws s3api put-bucket-versioning \
  --bucket my-org-logging-bucket-prod \
  --versioning-configuration Status=Enabled

# Block public access on logging bucket
aws s3api put-public-access-block \
  --bucket my-org-logging-bucket-prod \
  --public-access-block-configuration \
  "BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true"
```

## Step 5: Initialize Terraform

```bash
# Initialize Terraform (downloads providers)
terraform init

# Expected output:
# Terraform has been successfully initialized!
```

**What this does:**
- Downloads the AWS provider (~200MB)
- Creates `.terraform/` directory
- Creates `.terraform.lock.hcl` (commit this to version control)

## Step 6: Review the Plan

```bash
# Generate and review execution plan
terraform plan

# Save plan to a file for review
terraform plan -out=tfplan
```

**Review the plan output carefully:**

Expected resources to be created:
- `aws_s3_bucket.transcript_landing`
- `aws_s3_bucket_versioning.transcript_landing`
- `aws_s3_bucket_server_side_encryption_configuration.transcript_landing`
- `aws_s3_bucket_public_access_block.transcript_landing`
- `aws_s3_bucket_ownership_controls.transcript_landing`
- `aws_s3_bucket_policy.transcript_landing`
- `aws_s3_bucket_lifecycle_configuration.transcript_landing`
- `aws_iam_role.transcript_ingestion`
- `aws_iam_role_policy.transcript_ingestion`
- If `enable_kms = true`:
  - `aws_kms_key.transcript_key[0]`
  - `aws_kms_alias.transcript_key_alias[0]`
  - `aws_iam_role_policy.transcript_ingestion_kms[0]`

**Verify:**
- Bucket name: `ai-transcript-landing-{environment}`
- Region matches your configuration
- No unexpected changes or deletions

## Step 7: Deploy Infrastructure

```bash
# Apply the Terraform configuration
terraform apply

# Review the plan again when prompted
# Type 'yes' to confirm deployment
```

**Deployment takes approximately 30-60 seconds.**

**Expected output:**
```
Apply complete! Resources: 9 added, 0 changed, 0 destroyed.

Outputs:

bucket_name = "ai-transcript-landing-dev"
ingestion_role_arn = "arn:aws:iam::123456789012:role/transcript-ingestion-role-dev"
...
```

## Step 8: Verify Deployment

### Verify S3 Bucket

```bash
# Check bucket exists
aws s3 ls | grep ai-transcript-landing

# Verify encryption
aws s3api get-bucket-encryption --bucket ai-transcript-landing-dev

# Verify versioning
aws s3api get-bucket-versioning --bucket ai-transcript-landing-dev

# Verify public access block
aws s3api get-public-access-block --bucket ai-transcript-landing-dev
```

### Verify IAM Role

```bash
# Check role exists
aws iam get-role --role-name transcript-ingestion-role-dev

# Verify trust policy (should show external account ID and External ID)
aws iam get-role --role-name transcript-ingestion-role-dev \
  --query 'Role.AssumeRolePolicyDocument'

# Verify attached policies
aws iam list-role-policies --role-name transcript-ingestion-role-dev
```

### Verify KMS Key (if enabled)

```bash
# List KMS keys
aws kms list-aliases | grep transcript-landing

# Describe key
aws kms describe-key --key-id alias/transcript-landing-dev
```

## Step 9: Retrieve Configuration for External Provider

```bash
# Get all outputs
terraform output

# Get specific outputs
terraform output bucket_name
terraform output ingestion_role_arn

# Get complete integration instructions
terraform output external_provider_instructions
```

**Save this information to share with the external AI provider:**

```bash
# Export to file
terraform output external_provider_instructions > external_provider_config.txt
```

## Step 10: Test Upload (Optional)

Test the setup by uploading a sample file:

```bash
# Create a test transcript file
echo "Test transcript content" > test-transcript.vtt

# Upload using AWS CLI (SSE-S3)
aws s3 cp test-transcript.vtt s3://ai-transcript-landing-dev/ \
  --sse AES256

# Upload using AWS CLI (SSE-KMS, if enabled)
aws s3 cp test-transcript.vtt s3://ai-transcript-landing-dev/ \
  --sse aws:kms \
  --sse-kms-key-id $(terraform output -raw kms_key_id)

# Verify upload
aws s3 ls s3://ai-transcript-landing-dev/

# Verify encryption
aws s3api head-object \
  --bucket ai-transcript-landing-dev \
  --key test-transcript.vtt

# Clean up test file
aws s3 rm s3://ai-transcript-landing-dev/test-transcript.vtt
```

## Step 11: External Provider Configuration

**Share the following with the external AI provider:**

1. **Role ARN**: `terraform output ingestion_role_arn`
2. **External ID**: (from your secure storage)
3. **Bucket Name**: `terraform output bucket_name`
4. **Region**: `terraform output bucket_region`
5. **Encryption**: SSE-S3 or SSE-KMS (from configuration)

**Example integration code for external provider (Python + Boto3):**

```python
import boto3
from botocore.exceptions import ClientError

# Configuration
ROLE_ARN = "arn:aws:iam::YOUR_ACCOUNT:role/transcript-ingestion-role-dev"
EXTERNAL_ID = "YOUR_EXTERNAL_ID"
BUCKET_NAME = "ai-transcript-landing-dev"
REGION = "us-east-1"

# Assume the role
sts_client = boto3.client('sts')
assumed_role = sts_client.assume_role(
    RoleArn=ROLE_ARN,
    RoleSessionName='transcript-upload-session',
    ExternalId=EXTERNAL_ID
)

# Create S3 client with temporary credentials
credentials = assumed_role['Credentials']
s3_client = boto3.client(
    's3',
    region_name=REGION,
    aws_access_key_id=credentials['AccessKeyId'],
    aws_secret_access_key=credentials['SecretAccessKey'],
    aws_session_token=credentials['SessionToken']
)

# Upload file with encryption
try:
    s3_client.upload_file(
        'transcript.vtt',
        BUCKET_NAME,
        'transcripts/transcript-2024-01-15.vtt',
        ExtraArgs={
            'ServerSideEncryption': 'AES256'  # or 'aws:kms' if KMS is enabled
        }
    )
    print("Upload successful!")
except ClientError as e:
    print(f"Upload failed: {e}")
```

## Post-Deployment Tasks

### 1. Document the Deployment

Create internal documentation including:
- Bucket name and region
- IAM role ARN
- External ID storage location
- Contact information for external provider
- Monitoring and alerting setup

### 2. Set Up Monitoring

**CloudWatch Alarms:**

```bash
# Create alarm for large storage growth
aws cloudwatch put-metric-alarm \
  --alarm-name transcript-bucket-size-alarm \
  --alarm-description "Alert when bucket size exceeds 500GB" \
  --metric-name BucketSizeBytes \
  --namespace AWS/S3 \
  --statistic Average \
  --period 86400 \
  --evaluation-periods 1 \
  --threshold 536870912000 \
  --comparison-operator GreaterThanThreshold \
  --dimensions Name=BucketName,Value=ai-transcript-landing-dev Name=StorageType,Value=StandardStorage
```

**Enable CloudTrail (if not already enabled):**

```bash
# Create trail for API logging
aws cloudtrail create-trail \
  --name healthcare-ai-audit-trail \
  --s3-bucket-name my-org-cloudtrail-bucket

aws cloudtrail start-logging --name healthcare-ai-audit-trail
```

### 3. Set Up Cost Alerts

```bash
# Create budget alert
aws budgets create-budget \
  --account-id $(aws sts get-caller-identity --query Account --output text) \
  --budget file://budget.json
```

**budget.json:**
```json
{
  "BudgetName": "TranscriptStorageBudget",
  "BudgetLimit": {
    "Amount": "50",
    "Unit": "USD"
  },
  "TimeUnit": "MONTHLY",
  "BudgetType": "COST",
  "CostFilters": {
    "TagKeyValue": ["user:Project$Healthcare-AI-Transcription"]
  }
}
```

### 4. Enable AWS Config (Compliance)

For HIPAA compliance, enable AWS Config to track configuration changes:

```bash
aws configservice put-configuration-recorder \
  --configuration-recorder name=default,roleARN=arn:aws:iam::ACCOUNT:role/aws-service-role/config.amazonaws.com/AWSServiceRoleForConfig \
  --recording-group allSupported=true,includeGlobalResourceTypes=true

aws configservice put-delivery-channel \
  --delivery-channel name=default,s3BucketName=my-config-bucket

aws configservice start-configuration-recorder --configuration-recorder-name default
```

## Troubleshooting

### Issue: "Bucket name already exists"

**Solution:**
```hcl
# Edit terraform.tfvars, change environment or add suffix
environment = "dev-team1"
```

### Issue: "Access Denied" during apply

**Solution:**
```bash
# Verify your AWS credentials have required permissions
aws iam get-user
aws sts get-caller-identity

# Required permissions: S3, IAM, KMS (if enabled)
```

### Issue: External provider cannot upload

**Checklist:**
1. ✅ Role ARN is correct
2. ✅ External ID matches exactly (case-sensitive)
3. ✅ External account ID is correct
4. ✅ Using HTTPS (TLS)
5. ✅ Including encryption headers (SSE-S3 or SSE-KMS)

**Debug:**
```bash
# Test role assumption from external account
aws sts assume-role \
  --role-arn "arn:aws:iam::YOUR_ACCOUNT:role/transcript-ingestion-role-dev" \
  --role-session-name test \
  --external-id "YOUR_EXTERNAL_ID"
```

### Issue: KMS encryption errors

**Solution:**
```bash
# Verify KMS key exists and is enabled
aws kms describe-key --key-id alias/transcript-landing-dev

# Check key policy allows external account
aws kms get-key-policy \
  --key-id alias/transcript-landing-dev \
  --policy-name default
```

## Updating the Infrastructure

```bash
# Pull latest code
git pull

# Review changes
terraform plan

# Apply updates
terraform apply
```

## Disaster Recovery

### Backup State File

```bash
# Backup Terraform state before major changes
cp terraform.tfstate terraform.tfstate.backup-$(date +%Y%m%d)
```

### Restore from Backup

```bash
# If something goes wrong, restore state
cp terraform.tfstate.backup-YYYYMMDD terraform.tfstate
terraform plan  # Verify state is correct
```

## Decommissioning

**⚠️ WARNING:** This will delete the bucket and all transcripts.

```bash
# 1. Export/backup data first (if needed)
aws s3 sync s3://ai-transcript-landing-dev ./backup/

# 2. Empty the bucket (required before Terraform destroy in prod)
aws s3 rm s3://ai-transcript-landing-dev --recursive

# 3. Destroy infrastructure
terraform destroy

# 4. Verify all resources are deleted
aws s3 ls | grep ai-transcript-landing
aws iam list-roles | grep transcript-ingestion
```

## Security Best Practices

1. **Rotate External ID annually** - Update in terraform.tfvars and notify external provider
2. **Review IAM policies quarterly** - Ensure least privilege is maintained
3. **Monitor CloudTrail logs** - Set up alerts for unusual access patterns
4. **Enable MFA Delete** - For production buckets (manual setup required)
5. **Regular security audits** - Use AWS Security Hub and Config
6. **Encrypt state files** - Use S3 backend with encryption for team environments

## Compliance Checklist

- [ ] Encryption at rest enabled (SSE-S3 or KMS)
- [ ] Encryption in transit enforced (TLS-only bucket policy)
- [ ] Public access completely blocked
- [ ] Versioning enabled
- [ ] Access logging enabled (recommended)
- [ ] CloudTrail logging enabled
- [ ] IAM policies follow least privilege
- [ ] External ID configured (prevents confused deputy)
- [ ] Resources tagged for compliance tracking
- [ ] Cost monitoring alerts configured
- [ ] Backup/disaster recovery plan documented

## Next Steps

1. Schedule regular security reviews
2. Set up automated compliance scanning
3. Document incident response procedures
4. Plan for scaling (multiple regions, accounts)
5. Integrate with downstream processing systems

## Support

For issues or questions:
- Review Terraform logs: `terraform plan -out=tfplan`
- Check CloudTrail: AWS Console → CloudTrail → Event history
- Review IAM role trust policy: `aws iam get-role --role-name transcript-ingestion-role-{env}`
- Consult [AWS S3 documentation](https://docs.aws.amazon.com/s3/)
- Consult [Terraform AWS Provider docs](https://registry.terraform.io/providers/hashicorp/aws/latest/docs)

---

**Last Updated:** 2024
**Terraform Version:** >= 1.13.0
**AWS Provider:** ~> 6.33.0
