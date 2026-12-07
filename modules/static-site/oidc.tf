# --- Deploy pelo GitHub Actions via OIDC (sem access keys) -------------------

locals {
  github_oidc_url  = "https://token.actions.githubusercontent.com"
  github_oidc_host = "token.actions.githubusercontent.com"

  oidc_provider_arn = var.create_github_oidc ? (
    var.create_oidc_provider ? aws_iam_openid_connect_provider.github[0].arn : var.oidc_provider_arn
  ) : null

  deploy_s3_statements = [
    {
      Sid      = "ListSiteBucket"
      Effect   = "Allow"
      Action   = "s3:ListBucket"
      Resource = aws_s3_bucket.this.arn
    },
    {
      Sid      = "ManageSiteObjects"
      Effect   = "Allow"
      Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
      Resource = "${aws_s3_bucket.this.arn}/*"
    },
  ]

  deploy_cdn_statements = var.create_cdn ? [{
    Sid      = "InvalidateSiteDistribution"
    Effect   = "Allow"
    Action   = "cloudfront:CreateInvalidation"
    Resource = aws_cloudfront_distribution.this[0].arn
  }] : []
}

resource "aws_iam_openid_connect_provider" "github" {
  count = var.create_github_oidc && var.create_oidc_provider ? 1 : 0

  url            = local.github_oidc_url
  client_id_list = ["sts.amazonaws.com"]
  tags           = local.tags
}

resource "aws_iam_role" "deploy" {
  count = var.create_github_oidc ? 1 : 0

  name                 = "${local.name_prefix}-github-deploy"
  description          = "Deploy do site ${local.name_prefix} pelo GitHub Actions (${coalesce(var.github_repository, "-")}@${var.github_branch})"
  max_session_duration = 3600
  tags                 = local.tags

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "GitHubActionsOIDC"
      Effect    = "Allow"
      Principal = { Federated = local.oidc_provider_arn }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.github_oidc_host}:aud" = "sts.amazonaws.com"
          "${local.github_oidc_host}:sub" = "repo:${coalesce(var.github_repository, "-")}:ref:refs/heads/${var.github_branch}"
        }
      }
    }]
  })

  lifecycle {
    precondition {
      condition     = var.github_repository != null
      error_message = "github_repository (owner/repo) é obrigatório quando create_github_oidc = true."
    }

    precondition {
      condition     = var.create_oidc_provider || var.oidc_provider_arn != null
      error_message = "Informe oidc_provider_arn quando create_oidc_provider = false."
    }
  }
}

resource "aws_iam_role_policy" "deploy" {
  count = var.create_github_oidc ? 1 : 0

  name = "${local.name_prefix}-site-deploy"
  role = aws_iam_role.deploy[0].id

  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = concat(local.deploy_s3_statements, local.deploy_cdn_statements)
  })
}
