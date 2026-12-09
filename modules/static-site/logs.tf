# --- Logs de acesso (CloudFront + bucket de origem) ---------------------------
#
# Um bucket próprio recebe os logs padrão do CloudFront (prefixo cloudfront/)
# e os logs de acesso do bucket de origem (prefixo s3/). Detalhes no ADR 0005.

locals {
  access_logs_bucket_name = coalesce(var.access_logs_bucket_name, "${var.bucket_name}-logs")

  # Conta canônica "awslogsdelivery" que grava os logs padrão do CloudFront
  # (valor público e fixo, documentado pela AWS).
  cloudfront_log_delivery_canonical_id = "c4c1ede66af53448b93c283ce9448c4ba468c9432aa01d700d3878632f77d2d0"
}

data "aws_canonical_user_id" "current" {
  count = var.enable_access_logs ? 1 : 0
}

resource "aws_s3_bucket" "logs" {
  # Achados do Checkov aceitos de propósito (detalhes no ADR 0004/0005):
  #checkov:skip=CKV_AWS_18:É o próprio destino dos logs; registrar o acesso a ele criaria um ciclo.
  #checkov:skip=CKV_AWS_21:Logs só são gravados e expiram por ciclo de vida; versionamento só guardaria cópias.
  #checkov:skip=CKV_AWS_144:Logs de site estático não justificam o custo de replicação entre regiões.
  #checkov:skip=CKV_AWS_145:Logs de acesso do S3 exigem SSE-S3 no bucket de destino (SSE-KMS não é aceito).
  #checkov:skip=CKV2_AWS_62:Nenhum consumidor de eventos do bucket de logs.
  count = var.enable_access_logs ? 1 : 0

  bucket        = local.access_logs_bucket_name
  force_destroy = var.force_destroy
  tags          = local.tags

  lifecycle {
    precondition {
      condition     = length(local.access_logs_bucket_name) <= 63
      error_message = "O nome do bucket de logs passa de 63 caracteres: informe access_logs_bucket_name."
    }
  }
}

resource "aws_s3_bucket_public_access_block" "logs" {
  count = var.enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.logs[0].id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "logs" {
  #checkov:skip=CKV2_AWS_65:Os logs padrão do CloudFront só são entregues em bucket com ACL habilitada.
  count = var.enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.logs[0].id

  rule {
    object_ownership = "BucketOwnerPreferred"
  }
}

resource "aws_s3_bucket_acl" "logs" {
  count = var.enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.logs[0].id

  access_control_policy {
    owner {
      id = data.aws_canonical_user_id.current[0].id
    }

    grant {
      grantee {
        type = "CanonicalUser"
        id   = data.aws_canonical_user_id.current[0].id
      }
      permission = "FULL_CONTROL"
    }

    grant {
      grantee {
        type = "CanonicalUser"
        id   = local.cloudfront_log_delivery_canonical_id
      }
      permission = "FULL_CONTROL"
    }
  }

  depends_on = [aws_s3_bucket_ownership_controls.logs]
}

resource "aws_s3_bucket_server_side_encryption_configuration" "logs" {
  count = var.enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.logs[0].id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "logs" {
  count = var.enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.logs[0].id

  rule {
    id     = "expira-logs"
    status = "Enabled"

    filter {}

    expiration {
      days = var.access_logs_retention_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_policy" "logs" {
  count = var.enable_access_logs ? 1 : 0

  bucket = aws_s3_bucket.logs[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid       = "AllowS3ServerAccessLogs"
        Effect    = "Allow"
        Principal = { Service = "logging.s3.amazonaws.com" }
        Action    = "s3:PutObject"
        Resource  = "${aws_s3_bucket.logs[0].arn}/s3/*"
        Condition = {
          ArnLike = { "aws:SourceArn" = aws_s3_bucket.this.arn }
        }
      },
      {
        Sid       = "DenyInsecureTransport"
        Effect    = "Deny"
        Principal = "*"
        Action    = "s3:*"
        Resource  = [aws_s3_bucket.logs[0].arn, "${aws_s3_bucket.logs[0].arn}/*"]
        Condition = {
          Bool = { "aws:SecureTransport" = "false" }
        }
      },
    ]
  })

  depends_on = [aws_s3_bucket_public_access_block.logs]
}

# Logs de acesso do bucket de origem (corrige CKV_AWS_18).
resource "aws_s3_bucket_logging" "this" {
  count = var.enable_access_logs ? 1 : 0

  bucket        = aws_s3_bucket.this.id
  target_bucket = aws_s3_bucket.logs[0].id
  target_prefix = "s3/"

  depends_on = [aws_s3_bucket_policy.logs]
}
