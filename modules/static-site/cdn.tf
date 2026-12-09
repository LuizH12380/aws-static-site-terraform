# --- CloudFront + Origin Access Control --------------------------------------

locals {
  s3_origin_id = "s3-${var.bucket_name}"

  # Política gerenciada "Managed-CachingOptimized" (ID fixo e público da AWS).
  managed_caching_optimized_policy_id = "658327ea-f89d-4fab-a63d-7e88639e58f6"
}

resource "aws_cloudfront_origin_access_control" "this" {
  count = var.create_cdn ? 1 : 0

  name                              = "${local.name_prefix}-oac"
  description                       = "Acesso do CloudFront ao bucket ${var.bucket_name}"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

resource "aws_cloudfront_response_headers_policy" "security" {
  count = var.create_cdn ? 1 : 0

  name    = "${local.name_prefix}-security-headers"
  comment = "Cabeçalhos de segurança do site ${local.name_prefix}"

  security_headers_config {
    strict_transport_security {
      access_control_max_age_sec = 63072000 # 2 anos
      include_subdomains         = true
      preload                    = true
      override                   = true
    }

    content_type_options {
      override = true
    }

    frame_options {
      frame_option = "DENY"
      override     = true
    }

    referrer_policy {
      referrer_policy = "strict-origin-when-cross-origin"
      override        = true
    }

    xss_protection {
      protection = true
      mode_block = true
      override   = true
    }

    content_security_policy {
      content_security_policy = var.content_security_policy
      override                = true
    }
  }
}

resource "aws_cloudfront_distribution" "this" {
  # Achados do Checkov aceitos de propósito (detalhes no ADR 0004):
  #checkov:skip=CKV_AWS_68:WAF custa a partir de ~US$ 5/mês + regras; site estático sem formulário nem backend.
  #checkov:skip=CKV2_AWS_47:Depende do WAF (CKV_AWS_68); não há backend Java exposto ao Log4j.
  #checkov:skip=CKV_AWS_310:Failover de origem exige segundo bucket em outra região; S3 já tem 99,99% de disponibilidade.
  #checkov:skip=CKV_AWS_374:Site público para qualquer país; restrição geográfica não se aplica.
  count = var.create_cdn ? 1 : 0

  enabled             = true
  is_ipv6_enabled     = true
  comment             = "Site estático ${local.name_prefix}"
  default_root_object = var.default_root_object
  price_class         = var.price_class
  aliases             = var.aliases
  http_version        = "http2and3"
  tags                = local.tags

  origin {
    origin_id                = local.s3_origin_id
    domain_name              = aws_s3_bucket.this.bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.this[0].id
  }

  default_cache_behavior {
    target_origin_id           = local.s3_origin_id
    viewer_protocol_policy     = "redirect-to-https"
    allowed_methods            = ["GET", "HEAD"]
    cached_methods             = ["GET", "HEAD"]
    compress                   = true
    cache_policy_id            = local.managed_caching_optimized_policy_id
    response_headers_policy_id = aws_cloudfront_response_headers_policy.security[0].id
  }

  # Com OAC e sem s3:ListBucket, objeto inexistente volta como 403.
  custom_error_response {
    error_code            = 403
    response_code         = 404
    response_page_path    = "/${var.error_document}"
    error_caching_min_ttl = 60
  }

  custom_error_response {
    error_code            = 404
    response_code         = 404
    response_page_path    = "/${var.error_document}"
    error_caching_min_ttl = 60
  }

  # Logs padrão (gratuitos na entrega; paga-se o armazenamento). Corrige CKV_AWS_86.
  dynamic "logging_config" {
    for_each = var.enable_access_logs ? [1] : []

    content {
      bucket          = aws_s3_bucket.logs[0].bucket_domain_name
      prefix          = "cloudfront/"
      include_cookies = false
    }
  }

  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }

  viewer_certificate {
    cloudfront_default_certificate = var.acm_certificate_arn == null
    acm_certificate_arn            = var.acm_certificate_arn
    ssl_support_method             = var.acm_certificate_arn == null ? null : "sni-only"
    minimum_protocol_version       = var.acm_certificate_arn == null ? "TLSv1" : "TLSv1.2_2021"
  }

  lifecycle {
    precondition {
      condition     = length(var.aliases) == 0 || var.acm_certificate_arn != null
      error_message = "aliases exige acm_certificate_arn (certificado ACM em us-east-1)."
    }
  }
}
