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

output "access_logs_bucket_name" {
  description = "Bucket com os logs de acesso (prefixos cloudfront/ e s3/)."
  value       = module.static_site.access_logs_bucket_name
}

output "alarm_5xx_arn" {
  description = "ARN do alarme de erros 5xx (nulo na LocalStack)."
  value       = module.static_site.alarm_5xx_arn
}

output "alarm_topic_arn" {
  description = "Tópico SNS criado para o alarme (nulo sem alarm_email)."
  value       = module.static_site.alarm_topic_arn
}
