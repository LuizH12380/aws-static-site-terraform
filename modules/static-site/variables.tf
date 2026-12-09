variable "project" {
  description = "Nome curto do projeto (usado em nomes e na tag `project`)."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,30}[a-z0-9]$", var.project))
    error_message = "project deve ter 3 a 32 caracteres: letras minúsculas, números e hífen."
  }
}

variable "environment" {
  description = "Ambiente (usado em nomes e na tag `env`)."
  type        = string
  default     = "dev"

  validation {
    condition     = can(regex("^[a-z0-9]{2,12}$", var.environment))
    error_message = "environment deve ter 2 a 12 caracteres minúsculos/números (ex.: dev, prod)."
  }
}

variable "bucket_name" {
  description = "Nome globalmente único do bucket S3 de origem."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.bucket_name))
    error_message = "bucket_name deve seguir as regras de nome de bucket S3 (3-63 caracteres minúsculos, números, ponto e hífen)."
  }
}

variable "tags" {
  description = "Tags extras. As tags padrão project, env e managed-by são sempre aplicadas."
  type        = map(string)
  default     = {}
}

variable "force_destroy" {
  description = "Permite destruir o bucket mesmo com objetos (útil em ambientes de teste)."
  type        = bool
  default     = false
}

variable "noncurrent_version_expiration_days" {
  description = "Dias até apagar versões não atuais dos objetos (cada deploy gera uma)."
  type        = number
  default     = 30

  validation {
    condition     = var.noncurrent_version_expiration_days >= 1 && floor(var.noncurrent_version_expiration_days) == var.noncurrent_version_expiration_days
    error_message = "noncurrent_version_expiration_days deve ser um inteiro maior ou igual a 1."
  }
}

# --- Logs de acesso -----------------------------------------------------------

variable "enable_access_logs" {
  description = "Cria o bucket de logs e liga os logs padrão do CloudFront e os logs de acesso do bucket de origem. Custo: só o armazenamento no S3."
  type        = bool
  default     = true
}

variable "access_logs_bucket_name" {
  description = "Nome do bucket de logs. Nulo = \"<bucket_name>-logs\"."
  type        = string
  default     = null

  validation {
    condition     = var.access_logs_bucket_name == null || can(regex("^[a-z0-9][a-z0-9.-]{1,61}[a-z0-9]$", var.access_logs_bucket_name))
    error_message = "access_logs_bucket_name deve seguir as regras de nome de bucket S3."
  }
}

variable "access_logs_retention_days" {
  description = "Dias até apagar os logs de acesso."
  type        = number
  default     = 90

  validation {
    condition     = var.access_logs_retention_days >= 1 && floor(var.access_logs_retention_days) == var.access_logs_retention_days
    error_message = "access_logs_retention_days deve ser um inteiro maior ou igual a 1."
  }
}

# --- CDN -------------------------------------------------------------------

variable "create_cdn" {
  description = "Cria CloudFront + OAC + response headers policy. Desligue só para testar a parte S3 (ex.: LocalStack gratuita)."
  type        = bool
  default     = true
}

variable "default_root_object" {
  description = "Objeto servido em `/`."
  type        = string
  default     = "index.html"
}

variable "error_document" {
  description = "Página devolvida (com status 404) quando o objeto não existe."
  type        = string
  default     = "404.html"
}

variable "price_class" {
  description = "Classe de preço do CloudFront."
  type        = string
  default     = "PriceClass_100"

  validation {
    condition     = contains(["PriceClass_100", "PriceClass_200", "PriceClass_All"], var.price_class)
    error_message = "price_class deve ser PriceClass_100, PriceClass_200 ou PriceClass_All."
  }
}

variable "aliases" {
  description = "Domínios próprios (CNAMEs) da distribuição. Exige acm_certificate_arn."
  type        = list(string)
  default     = []
}

variable "acm_certificate_arn" {
  description = "ARN do certificado ACM em us-east-1 para os aliases. Nulo = certificado padrão *.cloudfront.net."
  type        = string
  default     = null
}

variable "content_security_policy" {
  description = "Valor do cabeçalho Content-Security-Policy."
  type        = string
  default     = "default-src 'self'; img-src 'self' data:; style-src 'self'; script-src 'self'; object-src 'none'; base-uri 'self'; form-action 'self'; frame-ancestors 'none'"
}

# --- Alarme de erros 5xx ------------------------------------------------------

variable "create_5xx_alarm" {
  description = "Cria alarme CloudWatch (us-east-1) da taxa de erros 5xx do CloudFront. Só vale com create_cdn = true. Custo: US$ 0,10/mês por alarme fora do nível gratuito (10 alarmes)."
  type        = bool
  default     = true
}

variable "alarm_5xx_threshold" {
  description = "Porcentagem média de respostas 5xx que dispara o alarme."
  type        = number
  default     = 5

  validation {
    condition     = var.alarm_5xx_threshold > 0 && var.alarm_5xx_threshold <= 100
    error_message = "alarm_5xx_threshold deve estar no intervalo (0, 100]."
  }
}

variable "alarm_5xx_evaluation_periods" {
  description = "Quantos períodos seguidos de 5 minutos acima do limite disparam o alarme."
  type        = number
  default     = 3

  validation {
    condition     = var.alarm_5xx_evaluation_periods >= 1 && floor(var.alarm_5xx_evaluation_periods) == var.alarm_5xx_evaluation_periods
    error_message = "alarm_5xx_evaluation_periods deve ser um inteiro maior ou igual a 1."
  }
}

variable "alarm_email" {
  description = "E-mail para notificar o alarme. Se informado, cria um tópico SNS com assinatura por e-mail (confirme o e-mail recebido)."
  type        = string
  default     = null

  validation {
    condition     = var.alarm_email == null || can(regex("^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", var.alarm_email))
    error_message = "alarm_email deve ser um endereço de e-mail válido."
  }
}

variable "alarm_sns_topic_arn" {
  description = "ARN de um tópico SNS existente (em us-east-1) para notificar o alarme."
  type        = string
  default     = null

  validation {
    condition     = var.alarm_sns_topic_arn == null || can(regex("^arn:aws[a-z-]*:sns:us-east-1:[0-9]{12}:[A-Za-z0-9_-]+$", var.alarm_sns_topic_arn))
    error_message = "alarm_sns_topic_arn deve ser o ARN de um tópico SNS em us-east-1."
  }
}

# --- Deploy via GitHub OIDC --------------------------------------------------

variable "create_github_oidc" {
  description = "Cria a IAM role de deploy assumível pelo GitHub Actions via OIDC."
  type        = bool
  default     = true
}

variable "create_oidc_provider" {
  description = "Cria o provedor OIDC do GitHub. Use false se a conta já tiver um (só pode existir um por URL) e informe oidc_provider_arn."
  type        = bool
  default     = true
}

variable "oidc_provider_arn" {
  description = "ARN de um provedor OIDC do GitHub já existente (quando create_oidc_provider = false)."
  type        = string
  default     = null
}

variable "github_repository" {
  description = "Repositório autorizado a fazer deploy, no formato owner/repo."
  type        = string
  default     = null

  validation {
    condition     = var.github_repository == null || can(regex("^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.github_repository))
    error_message = "github_repository deve estar no formato owner/repo (sem curingas)."
  }
}

variable "github_branch" {
  description = "Branch autorizada a fazer deploy."
  type        = string
  default     = "main"

  validation {
    condition     = can(regex("^[A-Za-z0-9_./-]+$", var.github_branch)) && !strcontains(var.github_branch, "*")
    error_message = "github_branch não pode conter curingas."
  }
}
