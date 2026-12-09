# Testes do módulo com provider simulado: nada é criado na AWS.
# Rode com: terraform init && terraform test

mock_provider "aws" {
  mock_resource "aws_s3_bucket" {
    defaults = {
      arn = "arn:aws:s3:::demo-dev-site-example"
    }
  }

  mock_resource "aws_cloudfront_distribution" {
    defaults = {
      arn         = "arn:aws:cloudfront::111122223333:distribution/EDFDVBD6EXAMPLE"
      id          = "EDFDVBD6EXAMPLE"
      domain_name = "d111111abcdef8.cloudfront.net"
    }
  }

  mock_resource "aws_iam_openid_connect_provider" {
    defaults = {
      arn = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
    }
  }

  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111122223333:demo-dev-alarmes"
    }
  }

  mock_resource "aws_cloudwatch_metric_alarm" {
    defaults = {
      arn = "arn:aws:cloudwatch:us-east-1:111122223333:alarm:demo-dev-cloudfront-5xx"
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::111122223333:role/demo-dev-github-deploy"
    }
  }
}

variables {
  project           = "demo"
  environment       = "dev"
  bucket_name       = "demo-dev-site-example"
  github_repository = "exemplo/site"
}

run "bucket_privado" {
  command = apply

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.this.block_public_acls,
      aws_s3_bucket_public_access_block.this.block_public_policy,
      aws_s3_bucket_public_access_block.this.ignore_public_acls,
      aws_s3_bucket_public_access_block.this.restrict_public_buckets,
    ])
    error_message = "Todo acesso público ao bucket deve ser bloqueado."
  }

  assert {
    condition     = one(aws_s3_bucket_ownership_controls.this.rule).object_ownership == "BucketOwnerEnforced"
    error_message = "ACLs devem ficar desabilitadas (BucketOwnerEnforced)."
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.this.rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "O bucket deve ter criptografia SSE-S3."
  }

  assert {
    condition     = one(aws_s3_bucket_versioning.this.versioning_configuration).status == "Enabled"
    error_message = "O versionamento deve estar habilitado."
  }

  assert {
    condition     = aws_s3_bucket.this.tags["project"] == "demo" && aws_s3_bucket.this.tags["env"] == "dev" && aws_s3_bucket.this.tags["managed-by"] == "terraform"
    error_message = "O bucket deve ter as tags padrão project, env e managed-by."
  }
}

run "oac_e_https" {
  command = apply

  assert {
    condition     = aws_cloudfront_origin_access_control.this[0].origin_access_control_origin_type == "s3"
    error_message = "O OAC deve ser do tipo s3."
  }

  assert {
    condition     = aws_cloudfront_origin_access_control.this[0].signing_behavior == "always" && aws_cloudfront_origin_access_control.this[0].signing_protocol == "sigv4"
    error_message = "O OAC deve sempre assinar com SigV4."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this[0].origin).origin_access_control_id == aws_cloudfront_origin_access_control.this[0].id
    error_message = "A origem da distribuição deve usar o OAC."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this[0].default_cache_behavior).viewer_protocol_policy == "redirect-to-https"
    error_message = "HTTP deve ser redirecionado para HTTPS."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this[0].default_cache_behavior).response_headers_policy_id == aws_cloudfront_response_headers_policy.security[0].id
    error_message = "A distribuição deve usar a response headers policy de segurança."
  }

  assert {
    condition     = aws_cloudfront_distribution.this[0].default_root_object == "index.html"
    error_message = "O objeto raiz deve ser index.html."
  }

  assert {
    condition     = aws_cloudfront_distribution.this[0].tags["managed-by"] == "terraform"
    error_message = "A distribuição deve ter as tags padrão."
  }

  assert {
    condition     = output.site_url == "https://d111111abcdef8.cloudfront.net"
    error_message = "site_url deve usar HTTPS e o domínio da distribuição."
  }
}

run "cabecalhos_de_seguranca" {
  command = apply

  assert {
    condition     = one(one(aws_cloudfront_response_headers_policy.security[0].security_headers_config).strict_transport_security).access_control_max_age_sec >= 31536000
    error_message = "HSTS deve ter max-age de pelo menos um ano."
  }

  assert {
    condition     = one(one(aws_cloudfront_response_headers_policy.security[0].security_headers_config).frame_options).frame_option == "DENY"
    error_message = "X-Frame-Options deve ser DENY."
  }

  assert {
    condition     = one(one(aws_cloudfront_response_headers_policy.security[0].security_headers_config).content_type_options).override
    error_message = "X-Content-Type-Options (nosniff) deve estar presente."
  }

  assert {
    condition     = one(one(aws_cloudfront_response_headers_policy.security[0].security_headers_config).referrer_policy).referrer_policy == "strict-origin-when-cross-origin"
    error_message = "Referrer-Policy deve ser strict-origin-when-cross-origin."
  }

  assert {
    condition     = strcontains(one(one(aws_cloudfront_response_headers_policy.security[0].security_headers_config).content_security_policy).content_security_policy, "default-src 'self'")
    error_message = "A CSP deve restringir default-src a 'self'."
  }
}

run "politica_do_bucket" {
  command = apply

  assert {
    condition = anytrue([
      for s in jsondecode(aws_s3_bucket_policy.this.policy).Statement :
      s.Effect == "Allow"
      && s.Principal == { Service = "cloudfront.amazonaws.com" }
      && s.Action == "s3:GetObject"
      && s.Resource == "arn:aws:s3:::demo-dev-site-example/*"
      && s.Condition.StringEquals["AWS:SourceArn"] == "arn:aws:cloudfront::111122223333:distribution/EDFDVBD6EXAMPLE"
    ])
    error_message = "A política deve liberar s3:GetObject só para o CloudFront da própria distribuição."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_s3_bucket_policy.this.policy).Statement :
      s.Effect == "Deny" && s.Action == "s3:*" && s.Condition.Bool["aws:SecureTransport"] == "false"
    ])
    error_message = "A política deve negar acesso sem TLS."
  }

  assert {
    condition     = length([for s in jsondecode(aws_s3_bucket_policy.this.policy).Statement : s if s.Effect == "Allow"]) == 1
    error_message = "Só deve existir uma declaração Allow (a do CloudFront)."
  }
}

run "trust_policy_oidc" {
  command = apply

  assert {
    condition     = aws_iam_openid_connect_provider.github[0].url == "https://token.actions.githubusercontent.com"
    error_message = "O provedor OIDC deve ser o do GitHub Actions."
  }

  assert {
    condition     = contains(aws_iam_openid_connect_provider.github[0].client_id_list, "sts.amazonaws.com")
    error_message = "A audiência do provedor OIDC deve ser sts.amazonaws.com."
  }

  assert {
    condition     = length(jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement) == 1
    error_message = "A trust policy deve ter uma única declaração."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement[0].Action == "sts:AssumeRoleWithWebIdentity"
    error_message = "A trust policy só deve permitir sts:AssumeRoleWithWebIdentity."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement[0].Principal.Federated == "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
    error_message = "A trust policy deve confiar apenas no provedor OIDC do GitHub."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:exemplo/site:ref:refs/heads/main"
    error_message = "A trust policy deve restringir o sub ao repositório e à branch main."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:aud"] == "sts.amazonaws.com"
    error_message = "A trust policy deve exigir aud = sts.amazonaws.com."
  }

  assert {
    condition     = !can(jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement[0].Condition.StringLike)
    error_message = "A trust policy não deve usar StringLike (curingas)."
  }

  assert {
    condition     = output.deploy_role_arn == "arn:aws:iam::111122223333:role/demo-dev-github-deploy"
    error_message = "O ARN da role deve ser exposto em deploy_role_arn."
  }
}

run "permissoes_minimas_de_deploy" {
  command = apply

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.deploy[0].policy).Statement : [
        for a in flatten([s.Action]) : !strcontains(a, "*")
      ]
    ]))
    error_message = "A política de deploy não pode ter curingas em Action."
  }

  assert {
    condition = alltrue(flatten([
      for s in jsondecode(aws_iam_role_policy.deploy[0].policy).Statement : [
        for r in flatten([s.Resource]) : r != "*"
      ]
    ]))
    error_message = "A política de deploy não pode usar Resource \"*\"."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_iam_role_policy.deploy[0].policy).Statement :
      s.Action == "cloudfront:CreateInvalidation" && s.Resource == "arn:aws:cloudfront::111122223333:distribution/EDFDVBD6EXAMPLE"
    ])
    error_message = "A role deve poder invalidar só a própria distribuição."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_iam_role_policy.deploy[0].policy).Statement :
      s.Action == "s3:ListBucket" && s.Resource == "arn:aws:s3:::demo-dev-site-example"
    ])
    error_message = "A role deve poder listar só o bucket do site."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_iam_role_policy.deploy[0].policy).Statement :
      toset(s.Action) == toset(["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]) && s.Resource == "arn:aws:s3:::demo-dev-site-example/*"
      if can(toset(s.Action))
    ])
    error_message = "A role deve poder ler, gravar e apagar objetos só do bucket do site."
  }
}

run "provedor_oidc_existente" {
  command = apply

  variables {
    create_oidc_provider = false
    oidc_provider_arn    = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
    github_branch        = "release"
  }

  assert {
    condition     = length(aws_iam_openid_connect_provider.github) == 0
    error_message = "Não deve criar outro provedor OIDC quando um ARN é informado."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement[0].Principal.Federated == var.oidc_provider_arn
    error_message = "A trust policy deve usar o provedor informado."
  }

  assert {
    condition     = jsondecode(aws_iam_role.deploy[0].assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:exemplo/site:ref:refs/heads/release"
    error_message = "A trust policy deve respeitar github_branch."
  }
}

run "somente_s3_sem_cdn_e_sem_oidc" {
  command = apply

  variables {
    create_cdn         = false
    create_github_oidc = false
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this) == 0 && length(aws_cloudfront_origin_access_control.this) == 0
    error_message = "Sem CDN não deve criar distribuição nem OAC."
  }

  assert {
    condition     = length(aws_iam_role.deploy) == 0 && length(aws_iam_openid_connect_provider.github) == 0
    error_message = "Sem OIDC não deve criar role nem provedor."
  }

  assert {
    condition     = length([for s in jsondecode(aws_s3_bucket_policy.this.policy).Statement : s if s.Effect == "Allow"]) == 0
    error_message = "Sem CDN a política não deve liberar leitura a ninguém."
  }

  assert {
    condition     = output.distribution_id == null && output.site_url == null
    error_message = "Sem CDN as saídas da distribuição devem ser nulas."
  }
}

run "sem_cdn_role_nao_invalida" {
  command = apply

  variables {
    create_cdn = false
  }

  assert {
    condition = !anytrue([
      for s in jsondecode(aws_iam_role_policy.deploy[0].policy).Statement :
      contains(flatten([s.Action]), "cloudfront:CreateInvalidation")
    ])
    error_message = "Sem CDN a role não precisa de permissão no CloudFront."
  }
}

run "repositorio_invalido" {
  command = plan

  variables {
    github_repository = "exemplo/*"
  }

  expect_failures = [var.github_repository]
}

run "oidc_exige_repositorio" {
  command = plan

  variables {
    github_repository = null
  }

  expect_failures = [aws_iam_role.deploy]
}

run "aliases_exigem_certificado" {
  command = plan

  variables {
    aliases = ["www.example.com"]
  }

  expect_failures = [aws_cloudfront_distribution.this]
}

run "ciclo_de_vida_padrao" {
  command = apply

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.this.rule).status == "Enabled"
    error_message = "A regra de ciclo de vida deve estar habilitada."
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.this.rule).noncurrent_version_expiration).noncurrent_days == 30
    error_message = "Versões não atuais devem expirar após 30 dias por padrão."
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.this.rule).abort_incomplete_multipart_upload).days_after_initiation == 7
    error_message = "Uploads multipart incompletos devem ser abortados após 7 dias."
  }
}

run "ciclo_de_vida_personalizado" {
  command = apply

  variables {
    noncurrent_version_expiration_days = 90
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.this.rule).noncurrent_version_expiration).noncurrent_days == 90
    error_message = "A retenção de versões não atuais deve seguir a variável."
  }
}

run "ciclo_de_vida_invalido" {
  command = plan

  variables {
    noncurrent_version_expiration_days = 0
  }

  expect_failures = [var.noncurrent_version_expiration_days]
}

# --- Logs de acesso (v0.3.0) ---------------------------------------------------

run "logs_de_acesso_padrao" {
  command = apply

  assert {
    condition     = aws_s3_bucket.logs[0].bucket == "demo-dev-site-example-logs"
    error_message = "O bucket de logs deve se chamar <bucket_name>-logs por padrão."
  }

  assert {
    condition = alltrue([
      aws_s3_bucket_public_access_block.logs[0].block_public_acls,
      aws_s3_bucket_public_access_block.logs[0].block_public_policy,
      aws_s3_bucket_public_access_block.logs[0].ignore_public_acls,
      aws_s3_bucket_public_access_block.logs[0].restrict_public_buckets,
    ])
    error_message = "O bucket de logs deve bloquear todo acesso público."
  }

  assert {
    condition     = one(one(aws_s3_bucket_server_side_encryption_configuration.logs[0].rule).apply_server_side_encryption_by_default).sse_algorithm == "AES256"
    error_message = "O bucket de logs deve usar SSE-S3 (exigido pelos logs de acesso do S3)."
  }

  assert {
    condition     = one(aws_s3_bucket_ownership_controls.logs[0].rule).object_ownership == "BucketOwnerPreferred"
    error_message = "Os logs padrão do CloudFront exigem ACL habilitada (BucketOwnerPreferred)."
  }

  assert {
    condition = contains([
      for g in one(aws_s3_bucket_acl.logs[0].access_control_policy).grant : one(g.grantee).id
      if g.permission == "FULL_CONTROL"
    ], "c4c1ede66af53448b93c283ce9448c4ba468c9432aa01d700d3878632f77d2d0")
    error_message = "A conta awslogsdelivery do CloudFront precisa de FULL_CONTROL no bucket de logs."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this[0].logging_config).bucket == aws_s3_bucket.logs[0].bucket_domain_name
    error_message = "A distribuição deve enviar os logs para o bucket de logs."
  }

  assert {
    condition     = one(aws_cloudfront_distribution.this[0].logging_config).prefix == "cloudfront/" && !one(aws_cloudfront_distribution.this[0].logging_config).include_cookies
    error_message = "Logs do CloudFront devem usar o prefixo cloudfront/ e não incluir cookies."
  }

  assert {
    condition     = aws_s3_bucket_logging.this[0].target_bucket == aws_s3_bucket.logs[0].id && aws_s3_bucket_logging.this[0].target_prefix == "s3/"
    error_message = "O bucket de origem deve enviar seus logs de acesso ao bucket de logs com prefixo s3/."
  }

  assert {
    condition     = one(aws_s3_bucket_lifecycle_configuration.logs[0].rule).status == "Enabled" && one(one(aws_s3_bucket_lifecycle_configuration.logs[0].rule).expiration).days == 90
    error_message = "Os logs devem expirar após 90 dias por padrão."
  }

  assert {
    condition = anytrue([
      for s in jsondecode(aws_s3_bucket_policy.logs[0].policy).Statement :
      s.Effect == "Allow" && s.Principal.Service == "logging.s3.amazonaws.com" && s.Condition.ArnLike["aws:SourceArn"] == aws_s3_bucket.this.arn
    ])
    error_message = "A política do bucket de logs deve aceitar logs do S3 só do bucket de origem."
  }

  assert {
    condition     = output.access_logs_bucket_name == "demo-dev-site-example-logs"
    error_message = "A saída access_logs_bucket_name deve trazer o nome do bucket de logs."
  }
}

run "logs_de_acesso_personalizados" {
  command = apply

  variables {
    access_logs_bucket_name    = "meus-logs-demo"
    access_logs_retention_days = 30
  }

  assert {
    condition     = aws_s3_bucket.logs[0].bucket == "meus-logs-demo"
    error_message = "access_logs_bucket_name deve definir o nome do bucket de logs."
  }

  assert {
    condition     = one(one(aws_s3_bucket_lifecycle_configuration.logs[0].rule).expiration).days == 30
    error_message = "A retenção dos logs deve seguir access_logs_retention_days."
  }
}

run "logs_de_acesso_desligados" {
  command = apply

  variables {
    enable_access_logs = false
  }

  assert {
    condition     = length(aws_s3_bucket.logs) == 0 && length(aws_s3_bucket_logging.this) == 0
    error_message = "Sem logs não deve existir bucket de logs nem logging no bucket de origem."
  }

  assert {
    condition     = length(aws_cloudfront_distribution.this[0].logging_config) == 0
    error_message = "Sem logs a distribuição não deve ter logging_config."
  }

  assert {
    condition     = output.access_logs_bucket_name == null
    error_message = "Sem logs a saída access_logs_bucket_name deve ser nula."
  }
}

run "logs_sem_cdn_so_do_s3" {
  command = apply

  variables {
    create_cdn = false
  }

  assert {
    condition     = length(aws_s3_bucket.logs) == 1 && length(aws_s3_bucket_logging.this) == 1
    error_message = "Sem CDN o bucket de origem continua com logs de acesso do S3."
  }
}

run "retencao_de_logs_invalida" {
  command = plan

  variables {
    access_logs_retention_days = 0
  }

  expect_failures = [var.access_logs_retention_days]
}

run "nome_do_bucket_de_logs_longo_demais" {
  command = plan

  variables {
    bucket_name = "a123456789012345678901234567890123456789012345678901234567890"
  }

  expect_failures = [aws_s3_bucket.logs]
}

# --- Alarme de erros 5xx (v0.3.0) ----------------------------------------------

run "alarme_5xx_padrao" {
  command = apply

  assert {
    condition     = aws_cloudwatch_metric_alarm.cloudfront_5xx[0].region == "us-east-1"
    error_message = "As métricas do CloudFront só existem em us-east-1: o alarme deve ficar lá."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.cloudfront_5xx[0].namespace == "AWS/CloudFront" &&
      aws_cloudwatch_metric_alarm.cloudfront_5xx[0].metric_name == "5xxErrorRate" &&
      aws_cloudwatch_metric_alarm.cloudfront_5xx[0].statistic == "Average" &&
      aws_cloudwatch_metric_alarm.cloudfront_5xx[0].comparison_operator == "GreaterThanThreshold"
    )
    error_message = "O alarme deve olhar a média de AWS/CloudFront 5xxErrorRate acima do limite."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.cloudfront_5xx[0].dimensions == tomap({ DistributionId = "EDFDVBD6EXAMPLE", Region = "Global" })
    error_message = "O alarme deve usar as dimensões DistributionId da distribuição e Region=Global."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.cloudfront_5xx[0].threshold == 5 && aws_cloudwatch_metric_alarm.cloudfront_5xx[0].evaluation_periods == 3 && aws_cloudwatch_metric_alarm.cloudfront_5xx[0].period == 300
    error_message = "Por padrão o alarme dispara com mais de 5% em 3 períodos de 5 minutos."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.cloudfront_5xx[0].treat_missing_data == "notBreaching"
    error_message = "Sem tráfego (sem dados) o alarme não deve disparar."
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.cloudfront_5xx[0].alarm_actions) == 0 && length(aws_sns_topic.alarms) == 0
    error_message = "Sem alarm_email nem alarm_sns_topic_arn não deve haver tópico nem ações."
  }

  assert {
    condition     = output.alarm_5xx_arn != null && output.alarm_topic_arn == null
    error_message = "Saídas: ARN do alarme preenchido e tópico nulo."
  }
}

run "alarme_5xx_com_email" {
  command = apply

  variables {
    alarm_email = "ops@example.com"
  }

  assert {
    condition     = aws_sns_topic.alarms[0].region == "us-east-1"
    error_message = "O tópico deve ficar na mesma região do alarme."
  }

  assert {
    condition     = aws_sns_topic_subscription.alarm_email[0].protocol == "email" && aws_sns_topic_subscription.alarm_email[0].endpoint == "ops@example.com"
    error_message = "Deve existir assinatura por e-mail para alarm_email."
  }

  assert {
    condition = (
      aws_cloudwatch_metric_alarm.cloudfront_5xx[0].alarm_actions == toset([aws_sns_topic.alarms[0].arn]) &&
      aws_cloudwatch_metric_alarm.cloudfront_5xx[0].ok_actions == toset([aws_sns_topic.alarms[0].arn])
    )
    error_message = "O alarme deve notificar o tópico criado ao disparar e ao voltar ao normal."
  }

  assert {
    condition     = output.alarm_topic_arn == aws_sns_topic.alarms[0].arn
    error_message = "A saída alarm_topic_arn deve trazer o tópico criado."
  }
}

run "alarme_5xx_com_topico_existente" {
  command = apply

  variables {
    alarm_sns_topic_arn = "arn:aws:sns:us-east-1:111122223333:existente"
    alarm_5xx_threshold = 1
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.cloudfront_5xx[0].alarm_actions == toset(["arn:aws:sns:us-east-1:111122223333:existente"])
    error_message = "O alarme deve notificar o tópico informado."
  }

  assert {
    condition     = length(aws_sns_topic.alarms) == 0
    error_message = "Com tópico existente nenhum tópico deve ser criado."
  }

  assert {
    condition     = aws_cloudwatch_metric_alarm.cloudfront_5xx[0].threshold == 1
    error_message = "O limite deve seguir alarm_5xx_threshold."
  }
}

run "alarme_5xx_desligado" {
  command = apply

  variables {
    create_5xx_alarm = false
    alarm_email      = "ops@example.com"
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.cloudfront_5xx) == 0 && length(aws_sns_topic.alarms) == 0
    error_message = "Com create_5xx_alarm = false não deve existir alarme nem tópico."
  }

  assert {
    condition     = output.alarm_5xx_arn == null
    error_message = "Sem alarme a saída alarm_5xx_arn deve ser nula."
  }
}

run "alarme_5xx_sem_cdn" {
  command = apply

  variables {
    create_cdn = false
  }

  assert {
    condition     = length(aws_cloudwatch_metric_alarm.cloudfront_5xx) == 0
    error_message = "Sem CDN não há métrica: o alarme não deve ser criado."
  }
}

run "limite_do_alarme_invalido" {
  command = plan

  variables {
    alarm_5xx_threshold = 0
  }

  expect_failures = [var.alarm_5xx_threshold]
}

run "email_do_alarme_invalido" {
  command = plan

  variables {
    alarm_email = "nao-e-email"
  }

  expect_failures = [var.alarm_email]
}

run "topico_do_alarme_fora_de_us_east_1" {
  command = plan

  variables {
    alarm_sns_topic_arn = "arn:aws:sns:sa-east-1:111122223333:existente"
  }

  expect_failures = [var.alarm_sns_topic_arn]
}
