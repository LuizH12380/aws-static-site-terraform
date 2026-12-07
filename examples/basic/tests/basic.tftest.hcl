# Testa a composição do exemplo nos dois modos, sem tocar na AWS.

mock_provider "aws" {}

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
    condition     = output.bucket_name == "exemplo-site-dev-123456"
    error_message = "O bucket deve ser criado com o nome informado."
  }
}
