# Secure Transcript Ingestion Layer

HIPAA-aligned AWS infrastructure for healthcare AI transcript storage using Terraform.

## Overview

This infrastructure creates a secure landing zone for AI-generated meeting transcripts (VTT/JSON files) that may contain Protected Health Information (PHI). It implements multiple layers of security controls aligned with HIPAA requirements.

## Architecture

```
External AI Provider (Account: 123456789012)
            |
            | Assumes Role with External ID
            v
    IAM Role: transcript-ingestion-role
            |
            | PutObject (Upload Only)
            v
    S3 Bucket: ai-transcript-landing-{env}
            |
            ├─ Encryption: SSE-S3 or KMS
            ├─ Versioning: Enabled
            ├─ Public Access: BLOCKED
            └─ Lifecycle: Standard → IA (30d) → Glacier (90d)
```

## Security Features

### ✅ Encryption at Rest
- **SSE-S3** (default): AWS-managed encryption keys, no additional cost
- **SSE-KMS** (optional): Customer-managed keys with audit trails, ~$1/month

### ✅ Encryption in Transit
- TLS-only access enforced via bucket policy
- All HTTP requests are denied

### ✅ Access Controls
- Block ALL public access (mandatory for PHI)
- Cross-account access with External ID (prevents confused deputy attacks)
- Least-privilege IAM role (upload only, no read/delete)
- Bucket owner enforced ownership (no ACL-based access)

### ✅ Data Integrity
- Versioning enabled (protects against accidental deletion/modification)
- Lifecycle policies for automatic archival

### ✅ Audit & Compliance
- Optional S3 access logging
- Optional KMS for detailed CloudTrail key usage logs
- All resources tagged for compliance tracking

## Prerequisites

- Terraform >= 1.13.0
- AWS CLI configured with appropriate credentials
- External AI provider's AWS Account ID
- Generated External ID (minimum 32 characters)

## Quick Start

### 1. Clone and Configure

```bash
# Copy the example variables file
cp terraform.tfvars.example terraform.tfvars

# Generate a secure External ID
openssl rand -hex 32

# Edit terraform.tfvars with your values
nano terraform.tfvars
```

### 2. Required Variables

Edit `terraform.tfvars` and set:

```hcl
environment         = "dev"                    # dev, staging, or prod
external_account_id = "123456789012"           # AI provider's AWS account
external_id         = "your-64-char-random-id" # Generated above
```

### 3. Deploy

```bash
# Initialize Terraform
terraform init

# Review the plan
terraform plan

# Deploy the infrastructure
terraform apply
```

### 4. Retrieve Outputs

```bash
# Get bucket name and role ARN for the external provider
terraform output bucket_name
terraform output ingestion_role_arn

# Get complete configuration summary
terraform output configuration_summary

# Get integration instructions
terraform output external_provider_instructions
```

## Configuration Options

### Encryption

**Default (SSE-S3):**
```hcl
enable_kms = false  # Free, AWS-managed keys
```

**Enhanced (KMS):**
```hcl
enable_kms = true   # ~$1/month + API charges, audit trails, key rotation
```

### Logging

**Enable S3 Access Logging:**
```hcl
enable_bucket_logging = true
logging_bucket_name   = "my-logging-bucket"  # Must exist separately
```

### Lifecycle Management

**Cost Optimization:**
```hcl
lifecycle_ia_days      = 30   # Move to Infrequent Access (46% savings)
lifecycle_glacier_days = 90   # Move to Glacier (83% savings)
```

**Disable Glacier:**
```hcl
lifecycle_glacier_days = 0
```

## Cost Estimates

Estimated monthly costs (us-east-1 pricing):

| Storage | Month 1 (Standard) | Month 2+ (IA) | Month 3+ (Glacier) |
|---------|-------------------|---------------|-------------------|
| 50 GB   | $1.15             | $0.75         | $0.20             |
| 500 GB  | $11.50            | $7.25         | $2.00             |
| 1 TB    | $23.00            | $13.80        | $4.10             |

**Add $1.00/month if KMS is enabled**

**Breakdown:**
- S3 Standard: $0.023/GB/month
- S3 IA: $0.0125/GB/month (after 30 days)
- S3 Glacier: $0.004/GB/month (after 90 days)
- KMS Key: $1.00/month + $0.03 per 10,000 API requests

## External Provider Setup

Provide the following information to the external AI transcription provider:

```bash
# Retrieve from Terraform outputs
terraform output external_provider_instructions
```

**AWS CLI Upload Example:**
```bash
# Assume the role
aws sts assume-role \
  --role-arn "arn:aws:iam::YOUR_ACCOUNT:role/transcript-ingestion-role-dev" \
  --role-session-name "transcript-upload" \
  --external-id "YOUR_EXTERNAL_ID"

# Upload a transcript
aws s3 cp transcript.vtt s3://ai-transcript-landing-dev/ \
  --region us-east-1 \
  --sse AES256
```

**With KMS:**
```bash
aws s3 cp transcript.vtt s3://ai-transcript-landing-dev/ \
  --region us-east-1 \
  --sse aws:kms \
  --sse-kms-key-id "arn:aws:kms:us-east-1:ACCOUNT:key/KEY_ID"
```

## Compliance Alignment

### HIPAA Requirements

| Requirement | Implementation |
|-------------|----------------|
| **Encryption at Rest** | ✅ SSE-S3 or KMS encryption on all objects |
| **Encryption in Transit** | ✅ TLS-only enforced via bucket policy |
| **Access Controls** | ✅ IAM role with least privilege, External ID |
| **Audit Logging** | ✅ Optional S3 access logs, KMS CloudTrail logs |
| **Data Integrity** | ✅ Versioning enabled, lifecycle management |
| **No Public Access** | ✅ All public access blocked |

## File Structure

```
.
├── main.tf                      # Core infrastructure resources
├── variables.tf                 # Input variable definitions
├── outputs.tf                   # Output values
├── terraform.tfvars.example     # Example configuration
├── .gitignore                   # Git ignore rules
└── README.md                    # This file
```

## Resources Created

- **S3 Bucket**: Primary storage for transcripts
- **S3 Bucket Versioning**: Data integrity protection
- **S3 Encryption Configuration**: Default encryption at rest
- **S3 Public Access Block**: Prevent public exposure
- **S3 Bucket Policy**: Enforce TLS and encryption
- **S3 Lifecycle Configuration**: Cost optimization
- **S3 Ownership Controls**: Bucket owner enforcement
- **IAM Role**: Cross-account ingestion access
- **IAM Role Policy**: Least-privilege upload permissions
- **KMS Key** (optional): Customer-managed encryption
- **KMS Alias** (optional): Easy key reference

## Security Best Practices

### ✅ DO
- Use strong External ID (minimum 32 characters, random)
- Keep `external_id` secret (store in secrets manager)
- Enable KMS for production environments
- Enable access logging for audit trails
- Review IAM policies regularly
- Use different buckets per environment
- Tag all resources for compliance tracking

### ❌ DON'T
- Share External ID in public repositories
- Grant read or delete permissions to external accounts
- Disable versioning (required for data integrity)
- Allow unencrypted uploads
- Use public buckets for PHI data
- Grant wildcard (*) permissions

## Troubleshooting

### External Provider Cannot Upload

**Check:**
1. Role ARN is correct
2. External ID matches exactly
3. External account ID is correct
4. TLS/HTTPS is being used
5. Encryption headers are included

**Debug:**
```bash
# Test role assumption
aws sts assume-role \
  --role-arn "ROLE_ARN" \
  --role-session-name "test" \
  --external-id "EXTERNAL_ID"
```

### Terraform Errors

**"Bucket already exists":**
- Bucket names are globally unique
- Change the environment variable or bucket name

**"Access Denied" on apply:**
- Ensure your AWS credentials have sufficient permissions
- Required: S3, IAM, KMS (if enabled)

## Maintenance

### Updating the Infrastructure

```bash
# Check for changes
terraform plan

# Apply updates
terraform apply
```

### Rotating External ID

```bash
# Generate new External ID
openssl rand -hex 32

# Update terraform.tfvars
external_id = "new-external-id"

# Apply changes
terraform apply

# Provide new External ID to external provider
```

### Monitoring

**CloudWatch Metrics:**
- S3 bucket size
- Number of objects
- Request counts

**CloudTrail:**
- KMS key usage (if KMS enabled)
- IAM role assumptions
- S3 API calls

## Destroying the Infrastructure

**⚠️ WARNING:** This will delete the bucket and all data (if `force_destroy = true` for dev environments).

```bash
# Production: Manually empty the bucket first
aws s3 rm s3://ai-transcript-landing-prod --recursive

# Destroy all resources
terraform destroy
```

## Support & Contact

For issues or questions:
- Review CloudTrail logs for API errors
- Check S3 bucket policies and IAM role trust policies
- Verify External ID configuration
- Consult AWS documentation: [S3 Security Best Practices](https://docs.aws.amazon.com/AmazonS3/latest/userguide/security-best-practices.html)

## License

This infrastructure code is provided as-is for healthcare AI transcript ingestion use cases.

---

**Last Updated:** 2024
**Terraform Version:** >= 1.13.0
**AWS Provider Version:** ~> 6.0
