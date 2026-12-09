variable "use_localstack" {
  description = "true = aplica na LocalStack (só a parte S3 e IAM); false = conta AWS real."
  type        = bool
  default     = false
}

variable "localstack_endpoint" {
  description = "URL da LocalStack quando use_localstack = true."
  type        = string
  default     = "http://localhost:4566"
}

variable "aws_region" {
  description = "Região do bucket. O CloudFront é global."
  type        = string
  default     = "us-east-1"
}

variable "project" {
  description = "Nome curto do projeto."
  type        = string
  default     = "static-site"
}

variable "environment" {
  description = "Ambiente."
  type        = string
  default     = "dev"
}

variable "bucket_name" {
  description = "Nome globalmente único do bucket (ex.: meu-site-dev-1a2b3c)."
  type        = string
}

variable "github_repository" {
  description = "Repositório autorizado a fazer deploy (owner/repo)."
  type        = string
  default     = "LuizH12380/aws-static-site-terraform"
}

variable "github_branch" {
  description = "Branch autorizada a fazer deploy."
  type        = string
  default     = "main"
}

variable "create_oidc_provider" {
  description = "false se a conta já tem o provedor OIDC do GitHub (informe oidc_provider_arn)."
  type        = bool
  default     = true
}

variable "oidc_provider_arn" {
  description = "ARN do provedor OIDC existente, quando create_oidc_provider = false."
  type        = string
  default     = null
}

variable "force_destroy" {
  description = "Permite destruir o bucket com objetos dentro."
  type        = bool
  default     = false
}

variable "enable_access_logs" {
  description = "Cria o bucket <bucket_name>-logs com os logs do CloudFront e do S3 (custo: só armazenamento)."
  type        = bool
  default     = true
}

variable "create_5xx_alarm" {
  description = "Cria o alarme CloudWatch de erros 5xx do CloudFront (US$ 0,10/mês fora do nível gratuito)."
  type        = bool
  default     = true
}

variable "alarm_email" {
  description = "E-mail que recebe o alarme 5xx via SNS (nulo = alarme sem notificação)."
  type        = string
  default     = null
}

variable "alarm_sns_topic_arn" {
  description = "Tópico SNS existente (us-east-1) para o alarme 5xx."
  type        = string
  default     = null
}
