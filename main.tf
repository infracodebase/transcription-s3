# ============================================================================
# Main Configuration - Secure Transcript Ingestion Layer
# ============================================================================
# HIPAA-Aligned Infrastructure for Healthcare AI Transcript Storage
#
# Security Features:
# - Encryption at rest (SSE-S3 or SSE-KMS)
# - Encryption in transit (TLS-only)
# - Block ALL public access
# - Cross-account access with External ID
# - Least-privilege IAM policies
# - Versioning enabled
# - Lifecycle policies for cost optimization
# ============================================================================

terraform {
  required_version = ">= 1.13.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.33.0"
    }
  }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = merge(
      {
        Environment        = var.environment
        ManagedBy          = "Terraform"
        Purpose            = "Transcript-Ingestion"
        DataClassification = "PHI"
        ComplianceScope    = "HIPAA"
      },
      var.tags
    )
  }
}

# ============================================================================
# Local Variables
# ============================================================================

locals {
  bucket_name = "ai-transcript-landing-${var.environment}"

  # Common tags for all resources
  common_tags = {
    Project     = "Healthcare-AI-Transcription"
    Environment = var.environment
  }
}

# ============================================================================
# KMS Key (Optional - Only created if enable_kms = true)
# ============================================================================
# KMS provides:
# - Enhanced encryption controls
# - Detailed CloudTrail audit logs
# - Key rotation capability
# - Granular access policies
#
# Cost: ~$1/month + ~$0.03 per 10,000 API requests
# ============================================================================

resource "aws_kms_key" "transcript_key" {
  count = var.enable_kms ? 1 : 0

  description             = "KMS key for encrypting AI transcript files in ${var.environment}"
  deletion_window_in_days = var.kms_key_deletion_window
  enable_key_rotation     = true # Automatic yearly key rotation for enhanced security

  # Key policy allowing S3 to use this key for encryption/decryption
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM User Permissions"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow S3 to use the key"
        Effect = "Allow"
        Principal = {
          Service = "s3.amazonaws.com"
        }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
      },
      {
        # Allow external account to use KMS for uploads
        Sid    = "Allow external account to encrypt objects"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${var.external_account_id}:root"
        }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService" = "s3.${var.aws_region}.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = merge(
    local.common_tags,
    {
      Name = "transcript-encryption-key-${var.environment}"
    }
  )
}

resource "aws_kms_alias" "transcript_key_alias" {
  count = var.enable_kms ? 1 : 0

  name          = "alias/transcript-landing-${var.environment}"
  target_key_id = aws_kms_key.transcript_key[0].key_id
}

# ============================================================================
# S3 Bucket - Primary Storage
# ============================================================================
# Core storage bucket for transcript files (VTT/JSON)
# ============================================================================

resource "aws_s3_bucket" "transcript_landing" {
  bucket = local.bucket_name

  # force_destroy = false prevents accidental deletion of bucket with PHI data
  # Set to true only in dev environments if needed
  force_destroy = var.environment == "dev" ? true : false

  tags = merge(
    local.common_tags,
    {
      Name = local.bucket_name
    }
  )
}

# ============================================================================
# S3 Versioning
# ============================================================================
# Versioning provides:
# - Protection against accidental deletion
# - Audit trail of file modifications
# - Required for HIPAA data integrity
# ============================================================================

resource "aws_s3_bucket_versioning" "transcript_landing" {
  bucket = aws_s3_bucket.transcript_landing.id

  versioning_configuration {
    status = "Enabled" # Cannot be disabled once enabled, only suspended
  }
}

# ============================================================================
# Server-Side Encryption
# ============================================================================
# Default encryption ensures ALL objects are encrypted at rest
# Two options:
# 1. SSE-S3 (default): Free, managed by AWS
# 2. SSE-KMS: Enhanced controls, audit logs, ~$1/month + API charges
# ============================================================================

resource "aws_s3_bucket_server_side_encryption_configuration" "transcript_landing" {
  bucket = aws_s3_bucket.transcript_landing.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = var.enable_kms ? "aws:kms" : "AES256"
      kms_master_key_id = var.enable_kms ? aws_kms_key.transcript_key[0].arn : null
    }
    bucket_key_enabled = var.enable_kms ? true : false # Reduces KMS API costs by ~99%
  }
}

# ============================================================================
# Public Access Block
# ============================================================================
# CRITICAL SECURITY CONTROL: Block ALL public access
# Required for HIPAA compliance - PHI must never be publicly accessible
# ============================================================================

resource "aws_s3_bucket_public_access_block" "transcript_landing" {
  bucket = aws_s3_bucket.transcript_landing.id

  block_public_acls       = true # Block public ACLs on bucket and objects
  block_public_policy     = true # Block public bucket policies
  ignore_public_acls      = true # Ignore any existing public ACLs
  restrict_public_buckets = true # Restrict public bucket policies
}

# ============================================================================
# Bucket Ownership Controls
# ============================================================================
# Enforce bucket owner ownership for all objects
# Prevents ACL-based access - all access controlled via bucket policy
# ============================================================================

resource "aws_s3_bucket_ownership_controls" "transcript_landing" {
  bucket = aws_s3_bucket.transcript_landing.id

  rule {
    object_ownership = "BucketOwnerEnforced" # Disables ACLs, enforces bucket policies
  }
}

# ============================================================================
# Bucket Policy - Security Controls
# ============================================================================
# Enforces:
# 1. TLS-only access (deny unencrypted HTTP requests)
# 2. Encrypted uploads only (deny unencrypted objects)
# ============================================================================

resource "aws_s3_bucket_policy" "transcript_landing" {
  bucket = aws_s3_bucket.transcript_landing.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        # Deny all non-HTTPS requests
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource = [
          aws_s3_bucket.transcript_landing.arn,
          "${aws_s3_bucket.transcript_landing.arn}/*"
        ]
        Condition = {
          Bool = {
            "aws:SecureTransport" = "false"
          }
        }
      },
      {
        # Deny unencrypted object uploads
        Sid       = "DenyUnencryptedObjectUploads"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.transcript_landing.arn}/*"
        Condition = {
          StringNotEquals = var.enable_kms ? {
            "s3:x-amz-server-side-encryption" = "aws:kms"
            } : {
            "s3:x-amz-server-side-encryption" = "AES256"
          }
        }
      }
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.transcript_landing]
}

# ============================================================================
# Lifecycle Policy - Cost Optimization
# ============================================================================
# Automatically transitions objects to cheaper storage classes:
# 1. Infrequent Access (IA) after 30 days: 50% cost reduction
# 2. Glacier (optional) after 90 days: 90% cost reduction
#
# Cost savings example (per GB/month):
# - Standard: $0.023
# - IA: $0.0125 (46% cheaper)
# - Glacier: $0.004 (83% cheaper)
# ============================================================================

resource "aws_s3_bucket_lifecycle_configuration" "transcript_landing" {
  bucket = aws_s3_bucket.transcript_landing.id

  rule {
    id     = "transition-to-ia-and-glacier"
    status = "Enabled"

    # Transition to Infrequent Access after configured days
    transition {
      days          = var.lifecycle_ia_days
      storage_class = "STANDARD_IA"
    }

    # Optional: Transition to Glacier (only if lifecycle_glacier_days > 0)
    dynamic "transition" {
      for_each = var.lifecycle_glacier_days > 0 ? [1] : []
      content {
        days          = var.lifecycle_glacier_days
        storage_class = "GLACIER"
      }
    }

    # Abort incomplete multipart uploads after 7 days to prevent cost accumulation
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }

    # Also apply lifecycle to older versions (since versioning is enabled)
    noncurrent_version_transition {
      noncurrent_days = var.lifecycle_ia_days
      storage_class   = "STANDARD_IA"
    }

    dynamic "noncurrent_version_transition" {
      for_each = var.lifecycle_glacier_days > 0 ? [1] : []
      content {
        noncurrent_days = var.lifecycle_glacier_days
        storage_class   = "GLACIER"
      }
    }
  }

  depends_on = [aws_s3_bucket_versioning.transcript_landing]
}

# ============================================================================
# S3 Access Logging Bucket
# ============================================================================
# Separate bucket to store access logs for audit trails
# Required for HIPAA compliance and security monitoring
# ============================================================================

resource "aws_s3_bucket" "logging" {
  bucket = "${local.bucket_name}-logs"

  # Allow destruction in dev, protect in prod
  force_destroy = var.environment == "dev" ? true : false

  tags = merge(
    local.common_tags,
    {
      Name    = "${local.bucket_name}-logs"
      Purpose = "Access-Logging"
    }
  )
}

# Block public access to logging bucket
resource "aws_s3_bucket_public_access_block" "logging" {
  bucket = aws_s3_bucket.logging.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Encrypt logs at rest
resource "aws_s3_bucket_server_side_encryption_configuration" "logging" {
  bucket = aws_s3_bucket.logging.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

# Lifecycle policy for logs - delete after retention period
resource "aws_s3_bucket_lifecycle_configuration" "logging" {
  bucket = aws_s3_bucket.logging.id

  rule {
    id     = "delete-old-logs"
    status = "Enabled"

    expiration {
      days = var.log_retention_days
    }

    # Abort incomplete multipart uploads for logging bucket
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

# ============================================================================
# S3 Bucket Logging
# ============================================================================
# Enables server access logging for audit trails
# Now always enabled for security and compliance
# ============================================================================

resource "aws_s3_bucket_logging" "transcript_landing" {
  bucket = aws_s3_bucket.transcript_landing.id

  target_bucket = aws_s3_bucket.logging.id
  target_prefix = "transcript-landing-access-logs/"
}

# ============================================================================
# IAM Role - Cross-Account Access
# ============================================================================
# Allows external AI provider to upload transcripts securely
#
# Security features:
# - External ID prevents confused deputy attacks
# - Least-privilege permissions (PutObject only)
# - Scoped to specific bucket and path
# ============================================================================

resource "aws_iam_role" "transcript_ingestion" {
  name        = "transcript-ingestion-role-${var.environment}"
  description = "Role for external AI transcription provider to upload files to ${local.bucket_name}"

  # Trust policy: Who can assume this role
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${var.external_account_id}:root"
        }
        Action = "sts:AssumeRole"
        Condition = {
          # External ID prevents confused deputy problem
          # The external provider must know this secret value to assume the role
          StringEquals = {
            "sts:ExternalId" = var.external_id
          }
        }
      }
    ]
  })

  # Maximum session duration: 1 hour (minimum needed for batch uploads)
  max_session_duration = 3600

  tags = merge(
    local.common_tags,
    {
      Name = "transcript-ingestion-role-${var.environment}"
    }
  )
}

# ============================================================================
# IAM Policy - Least Privilege Upload Permissions
# ============================================================================
# Grants ONLY the minimum permissions needed to upload files:
# - s3:PutObject: Upload new objects
# - s3:AbortMultipartUpload: Cancel failed large uploads
# - s3:ListMultipartUploadParts: Check multipart upload status
#
# DOES NOT GRANT:
# - s3:GetObject (cannot download)
# - s3:DeleteObject (cannot delete)
# - s3:ListBucket (cannot list files)
# ============================================================================

resource "aws_iam_role_policy" "transcript_ingestion" {
  name = "transcript-upload-policy"
  role = aws_iam_role.transcript_ingestion.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowTranscriptUpload"
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:AbortMultipartUpload",
          "s3:ListMultipartUploadParts"
        ]
        # Scoped to specific bucket and all objects within it
        Resource = "${aws_s3_bucket.transcript_landing.arn}/*"
      }
    ]
  })
}

# Optional: Add KMS permissions if KMS encryption is enabled
resource "aws_iam_role_policy" "transcript_ingestion_kms" {
  count = var.enable_kms ? 1 : 0

  name = "transcript-upload-kms-policy"
  role = aws_iam_role.transcript_ingestion.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowKMSEncryption"
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey"
        ]
        Resource = aws_kms_key.transcript_key[0].arn
        Condition = {
          StringEquals = {
            # Only allow KMS usage via S3 service
            "kms:ViaService" = "s3.${var.aws_region}.amazonaws.com"
          }
        }
      }
    ]
  })
}

# ============================================================================
# Data Sources
# ============================================================================

data "aws_caller_identity" "current" {}
