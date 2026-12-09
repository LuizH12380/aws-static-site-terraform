output "bucket_name" {
  description = "Nome do bucket de origem."
  value       = aws_s3_bucket.this.bucket
}

output "bucket_arn" {
  description = "ARN do bucket de origem."
  value       = aws_s3_bucket.this.arn
}

output "distribution_id" {
  description = "ID da distribuição CloudFront (nulo sem CDN)."
  value       = var.create_cdn ? aws_cloudfront_distribution.this[0].id : null
}

output "distribution_arn" {
  description = "ARN da distribuição CloudFront (nulo sem CDN)."
  value       = var.create_cdn ? aws_cloudfront_distribution.this[0].arn : null
}

output "distribution_domain_name" {
  description = "Domínio *.cloudfront.net da distribuição (nulo sem CDN)."
  value       = var.create_cdn ? aws_cloudfront_distribution.this[0].domain_name : null
}

output "site_url" {
  description = "URL HTTPS do site (nulo sem CDN)."
  value       = var.create_cdn ? "https://${aws_cloudfront_distribution.this[0].domain_name}" : null
}

output "deploy_role_arn" {
  description = "ARN da IAM role a configurar como variável AWS_ROLE_ARN no GitHub (nulo sem OIDC)."
  value       = var.create_github_oidc ? aws_iam_role.deploy[0].arn : null
}

output "oidc_provider_arn" {
  description = "ARN do provedor OIDC do GitHub usado na trust policy."
  value       = local.oidc_provider_arn
}

output "access_logs_bucket_name" {
  description = "Nome do bucket de logs de acesso (nulo com enable_access_logs = false)."
  value       = var.enable_access_logs ? aws_s3_bucket.logs[0].bucket : null
}

output "alarm_5xx_arn" {
  description = "ARN do alarme de erros 5xx (nulo sem CDN ou com create_5xx_alarm = false)."
  value       = local.create_5xx_alarm ? aws_cloudwatch_metric_alarm.cloudfront_5xx[0].arn : null
}

output "alarm_topic_arn" {
  description = "ARN do tópico SNS criado para o alarme (nulo sem alarm_email)."
  value       = local.create_topic ? aws_sns_topic.alarms[0].arn : null
}
