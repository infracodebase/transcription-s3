# ============================================================================
# Outputs - Secure Transcript Ingestion Layer
# ============================================================================
# These outputs provide the essential information needed by:
# 1. External AI provider (to configure their upload process)
# 2. Internal teams (for monitoring and integration)
# 3. Downstream processing systems

# ============================================================================
# S3 Bucket Information
# ============================================================================

output "bucket_name" {
  description = "Name of the S3 bucket for transcript storage. Use this in upload configurations."
  value       = aws_s3_bucket.transcript_landing.id
}

output "bucket_arn" {
  description = "ARN of the S3 bucket. Use for IAM policies and resource references."
  value       = aws_s3_bucket.transcript_landing.arn
}

output "bucket_region" {
  description = "AWS region where the bucket is deployed. Required for S3 client configuration."
  value       = aws_s3_bucket.transcript_landing.region
}

output "bucket_domain_name" {
  description = "FQDN of the bucket. Use for direct S3 API calls."
  value       = aws_s3_bucket.transcript_landing.bucket_domain_name
}

# ============================================================================
# Logging Bucket Information
# ============================================================================

output "logging_bucket_name" {
  description = "Name of the S3 bucket storing access logs for audit trails."
  value       = aws_s3_bucket.logging.id
}

output "logging_bucket_arn" {
  description = "ARN of the logging bucket."
  value       = aws_s3_bucket.logging.arn
}

# ============================================================================
# IAM Role Information
# ============================================================================

output "ingestion_role_arn" {
  description = "ARN of the IAM role for cross-account access. Provide this to the external AI provider."
  value       = aws_iam_role.transcript_ingestion.arn
}

output "ingestion_role_name" {
  description = "Name of the IAM role for cross-account access."
  value       = aws_iam_role.transcript_ingestion.name
}

# ============================================================================
# KMS Information (if enabled)
# ============================================================================

output "kms_key_id" {
  description = "ID of the KMS key used for encryption (if KMS is enabled). Use for encrypted uploads."
  value       = var.enable_kms ? aws_kms_key.transcript_key[0].id : null
}

output "kms_key_arn" {
  description = "ARN of the KMS key used for encryption (if KMS is enabled)."
  value       = var.enable_kms ? aws_kms_key.transcript_key[0].arn : null
}

output "kms_key_alias" {
  description = "Alias of the KMS key (if KMS is enabled). Use this in S3 upload configurations."
  value       = var.enable_kms ? aws_kms_alias.transcript_key_alias[0].name : null
}

# ============================================================================
# Configuration Summary
# ============================================================================

output "configuration_summary" {
  description = "Summary of the deployment configuration for documentation and handoff."
  value = {
    environment                 = var.environment
    bucket_name                 = aws_s3_bucket.transcript_landing.id
    logging_bucket_name         = aws_s3_bucket.logging.id
    region                      = var.aws_region
    versioning_enabled          = true
    encryption_type             = var.enable_kms ? "KMS" : "SSE-S3"
    logging_enabled             = true
    log_retention_days          = var.log_retention_days
    lifecycle_ia_days           = var.lifecycle_ia_days
    lifecycle_glacier_days      = var.lifecycle_glacier_days
    multipart_upload_abort_days = 7
    external_account_id         = var.external_account_id
  }
}

# ============================================================================
# Integration Instructions
# ============================================================================

output "external_provider_instructions" {
  description = "Instructions for the external AI provider to configure their upload process."
  value       = <<-EOT
    =============================================================================
    TRANSCRIPT UPLOAD CONFIGURATION
    =============================================================================

    Environment: ${var.environment}

    AWS Configuration:
    - Bucket Name:    ${aws_s3_bucket.transcript_landing.id}
    - Region:         ${var.aws_region}
    - Role ARN:       ${aws_iam_role.transcript_ingestion.arn}
    - External ID:    <provided separately - keep secret>

    Encryption:
    - Type:           ${var.enable_kms ? "KMS" : "SSE-S3"}
    ${var.enable_kms ? "- KMS Key ARN:    ${aws_kms_key.transcript_key[0].arn}" : ""}

    Upload Requirements:
    1. Use HTTPS only (TLS 1.2+)
    2. Assume the IAM role using External ID
    3. Upload files with server-side encryption header
    4. Supported formats: VTT, JSON

    AWS CLI Example:
    aws s3 cp transcript.vtt s3://${aws_s3_bucket.transcript_landing.id}/ \
      --region ${var.aws_region} \
      --sse ${var.enable_kms ? "aws:kms" : "AES256"} \
      ${var.enable_kms ? "--sse-kms-key-id ${aws_kms_key.transcript_key[0].arn}" : ""}

    =============================================================================
  EOT
}

# ============================================================================
# Cost Estimation
# ============================================================================

output "estimated_monthly_costs" {
  description = "Estimated monthly AWS costs for different storage volumes (USD)."
  value = {
    assumptions = "Costs are estimates based on us-east-1 pricing. Actual costs may vary."

    storage_50gb = {
      month_1_standard = "$1.15 (50GB * $0.023)"
      month_2_onwards  = "${var.enable_kms ? "$1.75" : "$0.75"} (IA + ${var.enable_kms ? "KMS" : "no KMS"})"
      glacier_3m       = var.lifecycle_glacier_days > 0 ? "$0.20 (Glacier)" : "N/A"
    }

    storage_500gb = {
      month_1_standard = "$11.50 (500GB * $0.023)"
      month_2_onwards  = "${var.enable_kms ? "$8.25" : "$7.25"} (IA + ${var.enable_kms ? "KMS" : "no KMS"})"
      glacier_3m       = var.lifecycle_glacier_days > 0 ? "$2.00 (Glacier)" : "N/A"
    }

    storage_1tb = {
      month_1_standard = "$23.00 (1024GB * $0.023)"
      month_2_onwards  = "${var.enable_kms ? "$14.80" : "$13.80"} (IA + ${var.enable_kms ? "KMS" : "no KMS"})"
      glacier_3m       = var.lifecycle_glacier_days > 0 ? "$4.10 (Glacier)" : "N/A"
    }

    breakdown = {
      s3_standard   = "$0.023 per GB/month"
      s3_ia         = "$0.0125 per GB/month"
      s3_glacier    = "$0.004 per GB/month"
      kms_key       = var.enable_kms ? "$1.00 per month" : "$0.00"
      data_transfer = "First 100 GB/month is free outbound"
    }

    notes = [
      "Storage costs are pay-per-GB (no minimum charge)",
      "IA transition reduces costs by ~46% after ${var.lifecycle_ia_days} days",
      var.lifecycle_glacier_days > 0 ? "Glacier transition reduces costs by ~83% after ${var.lifecycle_glacier_days} days" : "Glacier archival is disabled",
      var.enable_kms ? "KMS adds ~$1/month + $0.03 per 10,000 API requests" : "Using free SSE-S3 encryption",
      "Costs exclude data transfer, API requests, and retrieval fees"
    ]
  }
}
