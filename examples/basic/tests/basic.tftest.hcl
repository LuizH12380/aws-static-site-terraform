# Testa a composição do exemplo nos dois modos, sem tocar na AWS.

mock_provider "aws" {
  mock_resource "aws_sns_topic" {
    defaults = {
      arn = "arn:aws:sns:us-east-1:111122223333:static-site-dev-alarmes"
    }
  }
}

variables {
  bucket_name = "exemplo-site-dev-123456"
}

run "conta_real_cria_cdn_e_oidc" {
  command = apply

  variables {
    use_localstack = false
  }

  assert {
    condition     = output.distribution_id != null && startswith(output.site_url, "https://")
    error_message = "Na conta real o exemplo deve criar a distribuição CloudFront."
  }

  assert {
    condition     = output.deploy_role_arn != null
    error_message = "O exemplo deve criar a role de deploy via OIDC."
  }

  assert {
    condition     = output.access_logs_bucket_name == "exemplo-site-dev-123456-logs"
    error_message = "Na conta real o exemplo deve criar o bucket de logs."
  }

  assert {
    condition     = output.alarm_5xx_arn != null && output.alarm_topic_arn == null
    error_message = "Na conta real o exemplo deve criar o alarme 5xx, sem tópico se não houver e-mail."
  }
}

run "alarme_com_email_e_sem_logs" {
  command = apply

  variables {
    use_localstack     = false
    enable_access_logs = false
    alarm_email        = "ops@example.com"
  }

  assert {
    condition     = output.access_logs_bucket_name == null
    error_message = "enable_access_logs = false deve desligar o bucket de logs."
  }

  assert {
    condition     = output.alarm_topic_arn != null
    error_message = "alarm_email deve criar o tópico SNS do alarme."
  }
}

run "localstack_desliga_cdn" {
  command = apply

  variables {
    use_localstack = true
  }

  assert {
    condition     = output.distribution_id == null && output.site_url == null
    error_message = "Na LocalStack gratuita o CloudFront deve ficar desligado."
  }

  assert {
    condition     = output.alarm_5xx_arn == null
    error_message = "Sem CloudFront não há alarme 5xx."
  }

  assert {
    condition     = output.access_logs_bucket_name == "exemplo-site-dev-123456-logs"
    error_message = "Na LocalStack os logs de acesso do S3 continuam ligados."
  }

  assert {
    condition     = output.bucket_name == "exemplo-site-dev-123456"
    error_message = "O bucket deve ser criado com o nome informado."
  }
}
