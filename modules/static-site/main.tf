locals {
  name_prefix = "${var.project}-${var.environment}"

  default_tags = {
    project      = var.project
    env          = var.environment
    "managed-by" = "terraform"
  }

  tags = merge(var.tags, local.default_tags)
}

# --- Bucket de origem (sempre privado) ---------------------------------------

resource "aws_s3_bucket" "this" {
  # Achados do Checkov aceitos de propósito (detalhes no ADR 0004):
  #checkov:skip=CKV_AWS_18:Bucket só é lido pelo CloudFront via OAC; logs de acesso ficam para o CloudFront (roadmap).
  #checkov:skip=CKV_AWS_144:Replicação entre regiões dobra o custo; o conteúdo é reconstruível a partir do Git.
  #checkov:skip=CKV_AWS_145:Conteúdo público servido pelo CloudFront; SSE-S3 basta e SSE-KMS exigiria chave paga e grant ao CloudFront.
  #checkov:skip=CKV2_AWS_62:Nenhum consumidor de eventos do bucket; notificações não agregam a um site estático.
  bucket        = var.bucket_name
  force_destroy = var.force_destroy
  tags          = local.tags
}

resource "aws_s3_bucket_public_access_block" "this" {
  bucket = aws_s3_bucket.this.id

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_ownership_controls" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_versioning" "this" {
  bucket = aws_s3_bucket.this.id

  versioning_configuration {
    status = "Enabled"
  }
}

# Com versionamento ligado, cada deploy deixa versões antigas: expira depois
# de N dias e aborta uploads multipart esquecidos (custo de armazenamento).
resource "aws_s3_bucket_lifecycle_configuration" "this" {
  bucket = aws_s3_bucket.this.id

  rule {
    id     = "expira-versoes-antigas"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.noncurrent_version_expiration_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # A regra só faz sentido depois que o versionamento existe.
  depends_on = [aws_s3_bucket_versioning.this]
}

locals {
  deny_insecure_transport = {
    Sid       = "DenyInsecureTransport"
    Effect    = "Deny"
    Principal = "*"
    Action    = "s3:*"
    Resource  = [aws_s3_bucket.this.arn, "${aws_s3_bucket.this.arn}/*"]
    Condition = {
      Bool = { "aws:SecureTransport" = "false" }
    }
  }

  allow_cloudfront_oac = var.create_cdn ? [{
    Sid       = "AllowCloudFrontOAC"
    Effect    = "Allow"
    Principal = { Service = "cloudfront.amazonaws.com" }
    Action    = "s3:GetObject"
    Resource  = "${aws_s3_bucket.this.arn}/*"
    Condition = {
      StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.this[0].arn }
    }
  }] : []
}

resource "aws_s3_bucket_policy" "this" {
  bucket = aws_s3_bucket.this.id

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat(local.allow_cloudfront_oac, [local.deny_insecure_transport])
  })

  # O bloqueio de acesso público precisa existir antes da política.
  depends_on = [aws_s3_bucket_public_access_block.this]
}
