# ============================================================================
# Variables - Secure Transcript Ingestion Layer
# ============================================================================
# This file defines all configurable parameters for the HIPAA-aligned
# transcript storage infrastructure.

variable "environment" {
  description = "Environment name (dev, staging, prod). Used for bucket naming and tagging."
  type        = string
  validation {
    condition     = can(regex("^(dev|staging|prod)$", var.environment))
    error_message = "Environment must be dev, staging, or prod."
  }
}

variable "external_account_id" {
  description = "AWS Account ID of the external AI transcription provider. Required for cross-account access."
  type        = string
  validation {
    condition     = can(regex("^[0-9]{12}$", var.external_account_id))
    error_message = "External account ID must be a 12-digit AWS account number."
  }
}

variable "external_id" {
  description = "External ID for secure cross-account access. Prevents confused deputy problem. Generate a unique, hard-to-guess value."
  type        = string
  sensitive   = true
  validation {
    condition     = length(var.external_id) >= 32
    error_message = "External ID must be at least 32 characters for security. Use a UUID or random string."
  }
}

variable "enable_kms" {
  description = "Enable KMS encryption instead of SSE-S3. Provides enhanced security and audit trails but increases costs (~$1/month + API charges)."
  type        = bool
  default     = false
}

variable "enable_bucket_logging" {
  description = "Enable S3 access logging. Recommended for HIPAA compliance and audit trails. Requires a separate logging bucket."
  type        = bool
  default     = false
}

variable "logging_bucket_name" {
  description = "Name of the S3 bucket to store access logs. Required if enable_bucket_logging is true."
  type        = string
  default     = ""
}

variable "lifecycle_ia_days" {
  description = "Number of days before transitioning objects to Infrequent Access storage class. Reduces storage costs for older files."
  type        = number
  default     = 30
  validation {
    condition     = var.lifecycle_ia_days >= 30
    error_message = "IA transition must be at least 30 days per S3 requirements."
  }
}

variable "lifecycle_glacier_days" {
  description = "Number of days before transitioning objects to Glacier. Set to 0 to disable Glacier archival."
  type        = number
  default     = 90
  validation {
    condition     = var.lifecycle_glacier_days == 0 || var.lifecycle_glacier_days >= 90
    error_message = "Glacier transition must be 0 (disabled) or at least 90 days."
  }
}

variable "aws_region" {
  description = "AWS region for resource deployment. For India-based organizations, use ap-south-1 (Mumbai) for data residency and low latency."
  type        = string
  default     = "ap-south-1" # Mumbai region - best for India-based organizations
  validation {
    condition = contains([
      "ap-south-1",      # Mumbai (recommended for India)
      "ap-southeast-1",  # Singapore (alternative)
      "us-east-1",       # US East (dev/test only)
      "eu-central-1"     # Frankfurt (for EU operations)
    ], var.aws_region)
    error_message = "Region must be one of: ap-south-1 (Mumbai - recommended for India), ap-southeast-1 (Singapore), us-east-1, eu-central-1"
  }
}

variable "kms_key_deletion_window" {
  description = "KMS key deletion waiting period in days (7-30). Prevents accidental key deletion."
  type        = number
  default     = 30
  validation {
    condition     = var.kms_key_deletion_window >= 7 && var.kms_key_deletion_window <= 30
    error_message = "KMS deletion window must be between 7 and 30 days."
  }
}

variable "tags" {
  description = "Additional tags for all resources. Useful for cost tracking and compliance."
  type        = map(string)
  default     = {}
}
