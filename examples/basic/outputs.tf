output "bucket_name" {
  description = "Use como variável SITE_BUCKET no GitHub."
  value       = module.static_site.bucket_name
}

output "distribution_id" {
  description = "Use como variável CLOUDFRONT_DISTRIBUTION_ID no GitHub."
  value       = module.static_site.distribution_id
}

output "site_url" {
  description = "URL HTTPS do site."
  value       = module.static_site.site_url
}

output "deploy_role_arn" {
  description = "Use como variável AWS_ROLE_ARN no GitHub."
  value       = module.static_site.deploy_role_arn
}
