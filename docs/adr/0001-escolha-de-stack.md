# ADR 0001 — Escolha de stack

- **Status:** Aceito
- **Data:** 2026-12-07

## Contexto

Quero um projeto de portfólio que exercite três práticas ao mesmo tempo:
infraestrutura como código (IaC), IAM de menor privilégio e CI/CD sem
credenciais fixas. O caso de uso escolhido é o mais comum na AWS: hospedar
um site estático com HTTPS, sem deixar o bucket público.

## Decisão

- **Terraform** (>= 1.9, testado com 1.17) com o provider `hashicorp/aws` 6.x,
  organizado em um **módulo reutilizável** (`modules/static-site`) e um
  **exemplo** (`examples/basic`) que consome o módulo.
- **S3 privado + CloudFront com Origin Access Control (OAC)**: o bucket bloqueia
  todo acesso público e só aceita `s3:GetObject` assinado pelo CloudFront da
  própria distribuição (condição `AWS:SourceArn`).
- **HTTPS obrigatório** (`redirect-to-https`, TLS mínimo 1.2) e uma
  **response headers policy** com HSTS, CSP, `X-Frame-Options`,
  `X-Content-Type-Options` e `Referrer-Policy`.
- **GitHub Actions + OIDC**: o deploy assume uma IAM role cuja trust policy só
  aceita tokens do repositório e da branch `main`. Nenhuma access key é criada.
- **Script de deploy em Python 3.12+ com boto3** (`scripts/deploy.py`): sincroniza
  a pasta do site com o bucket (com `Content-Type` e `Cache-Control` corretos,
  apagando arquivos órfãos) e cria a invalidação do CloudFront.
- **Testes:** `terraform test` com `mock_provider` (módulo), pytest + moto
  (script de deploy) e um teste de integração contra a LocalStack 4.9 (parte S3).
- **uv** para gerenciar o ambiente Python.

## Alternativas consideradas

- **AWS CDK / CloudFormation:** bons, mas Terraform é mais portável e tem
  `terraform test` com mocks nativos, ideal para validar sem conta real.
- **Bucket com website hosting público:** mais simples, porém expõe o bucket e
  não oferece HTTPS no endpoint do S3. Rejeitado.
- **Origin Access Identity (OAI):** legado; a AWS recomenda OAC.
- **Access keys em secrets do GitHub:** credencial de longa duração que vaza e
  precisa de rotação. Rejeitado em favor de OIDC.
- **Script de deploy em shell com AWS CLI:** curto, mas difícil de testar
  unitariamente; com boto3 dá para usar moto e LocalStack nos testes.

## Consequências

- O módulo pode ser reaproveitado em outros sites apenas mudando variáveis.
- CloudFront e o provedor OIDC não rodam na LocalStack gratuita; são cobertos
  por `terraform validate` + `terraform test` com `mock_provider` (ver ADR 0002).
- O deploy depende de Python + boto3 no runner (instalados via uv).
