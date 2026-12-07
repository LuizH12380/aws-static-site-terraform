# ADR 0002 — LocalStack em vez de conta AWS real

- **Status:** Aceito
- **Data:** 2026-12-07

## Contexto

O projeto é de portfólio e não deve gerar custo nem depender de credenciais
AWS. Mesmo assim, a infraestrutura precisa ser testável de ponta a ponta e
ficar pronta para ser aplicada numa conta real.

## Decisão

- Todo teste local e de CI roda contra a **LocalStack fixada em
  `localstack/localstack:4.9`** (a imagem `latest` exige token pago), com
  credenciais falsas (`test`/`test`, região `us-east-1`).
- O exemplo `examples/basic` tem a variável **`use_localstack`**: quando `true`,
  o provider aponta os endpoints (S3, IAM, STS, CloudFront) para a LocalStack e
  o CloudFront é desligado (`create_cdn = false`). O provedor OIDC e a role de
  deploy são criados na LocalStack (IAM emulado), mas lá as políticas não são
  avaliadas e não existe token real do GitHub.
- O que a LocalStack gratuita não suporta ou não avalia (CloudFront, OAC,
  response headers policy, efeito real da trust policy OIDC e da política do
  bucket) é validado com `terraform validate` e `terraform test` usando
  `mock_provider "aws"`.
- Um workflow `deploy.yml` para conta real existe, mas só roda manualmente
  (`workflow_dispatch`) e falha com mensagem clara se a variável
  `AWS_ROLE_ARN` não estiver configurada.

## Alternativas consideradas

- **Conta real no nível gratuito:** testaria tudo, mas exige cartão, credenciais
  e cuidado com custo/limpeza. Fica documentado no README como passo opcional.
- **Só `terraform plan`/mocks, sem LocalStack:** não provaria que o upload e os
  `Content-Type` funcionam numa API S3 de verdade.
- **LocalStack Pro:** cobriria CloudFront, mas é paga.

## Consequências

- O teste de integração cobre bucket, upload, objetos e `Content-Type`; a
  distribuição CloudFront real só é exercitada numa conta real.
- Diferenças de comportamento entre LocalStack e AWS (ex.: políticas de bucket
  não são aplicadas por padrão na LocalStack) não são detectadas pelos testes.
