module "static_site" {
  source = "../../modules/static-site"

  project       = var.project
  environment   = var.environment
  bucket_name   = var.bucket_name
  force_destroy = var.force_destroy || var.use_localstack

  # CloudFront não existe na LocalStack gratuita: desligado nesse modo
  # e validado por terraform test com mock_provider.
  create_cdn = !var.use_localstack

  create_github_oidc   = true
  create_oidc_provider = var.create_oidc_provider
  oidc_provider_arn    = var.oidc_provider_arn
  github_repository    = var.github_repository
  github_branch        = var.github_branch
}
