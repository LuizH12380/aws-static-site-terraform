locals {
  # Com use_localstack = true todos os serviços usados apontam para a LocalStack.
  # Com false (conta real) os endpoints ficam nulos e o provider usa os padrões da AWS.
  localstack_endpoint = var.use_localstack ? var.localstack_endpoint : null
}

provider "aws" {
  region = var.aws_region

  # Credenciais falsas só no modo LocalStack; na conta real use o fluxo
  # normal (perfil SSO, variáveis de ambiente ou OIDC no CI).
  access_key = var.use_localstack ? "test" : null
  secret_key = var.use_localstack ? "test" : null

  skip_credentials_validation = var.use_localstack
  skip_metadata_api_check     = var.use_localstack
  skip_requesting_account_id  = var.use_localstack
  s3_use_path_style           = var.use_localstack

  endpoints {
    s3         = local.localstack_endpoint
    iam        = local.localstack_endpoint
    sts        = local.localstack_endpoint
    cloudfront = local.localstack_endpoint
    cloudwatch = local.localstack_endpoint
    sns        = local.localstack_endpoint
  }

  default_tags {
    tags = {
      project      = var.project
      env          = var.environment
      "managed-by" = "terraform"
    }
  }
}
