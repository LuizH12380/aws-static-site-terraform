# aws-static-site-terraform

[![CI](https://github.com/LuizH12380/aws-static-site-terraform/actions/workflows/ci.yml/badge.svg)](https://github.com/LuizH12380/aws-static-site-terraform/actions/workflows/ci.yml)
[![Licença: MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue.svg)](LICENSE)

Hospedagem de **site estático na AWS** com **S3 privado + CloudFront (Origin Access
Control)**, HTTPS, cabeçalhos de segurança e **deploy pelo GitHub Actions sem chave
fixa** (OIDC + IAM role restrita ao repositório e à branch `main`). Tudo em
**Terraform**, num módulo reutilizável (`modules/static-site`) com um exemplo
pronto (`examples/basic`).

> Projeto de portfólio. Nenhum recurso é criado numa conta AWS real: os testes rodam
> com `mock_provider` do Terraform, com moto e contra a LocalStack 4.9. O passo a
> passo para usar numa conta real está [mais abaixo](#publicar-numa-conta-real).

## Por que existe

Para exercitar, num caso de uso pequeno e realista:

- **Infraestrutura como código** testável (`terraform test` com provider simulado);
- **IAM de menor privilégio**: o bucket só aceita leitura assinada pela própria
  distribuição; a role de deploy só lista/grava/apaga objetos desse bucket e invalida
  essa distribuição, sem `*` em Action ou Resource;
- **CI/CD sem segredos**: o GitHub Actions troca um token OIDC por credenciais
  temporárias; não existe access key guardada em lugar nenhum.

## Arquitetura

```mermaid
flowchart LR
    V([Visitante]) -- HTTPS --> CF[CloudFront<br/>redirect-to-https<br/>headers de segurança]
    CF -- "SigV4 via OAC<br/>s3:GetObject" --> S3[(S3 privado<br/>Block Public Access<br/>SSE-S3 + versionamento)]

    subgraph GitHub
      GH[GitHub Actions<br/>deploy.yml]
    end

    GH -- "1. token OIDC<br/>(sub = repo:owner/repo:ref:refs/heads/main)" --> STS[AWS STS<br/>AssumeRoleWithWebIdentity]
    STS -- "2. credenciais de 1 h" --> GH
    GH -- "3. scripts/deploy.py<br/>PutObject / DeleteObject" --> S3
    GH -- "4. CreateInvalidation /*" --> CF
    STS -. "trust policy" .- R[IAM role de deploy<br/>menor privilégio]
```

O que o módulo cria:

| Recurso | Detalhe |
|---|---|
| `aws_s3_bucket` + public access block + ownership controls | bucket privado, ACLs desligadas (`BucketOwnerEnforced`), SSE-S3, versionamento |
| `aws_s3_bucket_policy` | `Allow s3:GetObject` só para `cloudfront.amazonaws.com` com `AWS:SourceArn` = a distribuição; `Deny` sem TLS |
| `aws_cloudfront_origin_access_control` | tipo `s3`, assinatura `always`, `sigv4` |
| `aws_cloudfront_distribution` | `redirect-to-https`, HTTP/2 e 3, IPv6, cache `Managed-CachingOptimized`, 403/404 → `/404.html` |
| `aws_cloudfront_response_headers_policy` | HSTS (2 anos), CSP, `X-Frame-Options: DENY`, `nosniff`, `Referrer-Policy` |
| `aws_iam_openid_connect_provider` (opcional) | `token.actions.githubusercontent.com`, audiência `sts.amazonaws.com` |
| `aws_iam_role` + `aws_iam_role_policy` | trust com `StringEquals` em `aud` e `sub` (repo + branch); permissões mínimas |

Todos os recursos que aceitam tags recebem `project`, `env` e `managed-by=terraform`.

## Requisitos

- Terraform >= 1.9 (testado com 1.17)
- Python 3.12+ e [uv](https://docs.astral.sh/uv/)
- Docker (só para os testes de integração com a LocalStack)
- Opcional: [tflint](https://github.com/terraform-linters/tflint)

## Como rodar e testar

```bash
git clone https://github.com/LuizH12380/aws-static-site-terraform.git
cd aws-static-site-terraform
uv sync

# 1) Testes do módulo e do exemplo (provider simulado, sem AWS e sem rede da AWS)
(cd modules/static-site && terraform init -backend=false && terraform test)
(cd examples/basic      && terraform init -backend=false && terraform test)

# 2) Lint
terraform fmt -check -recursive
tflint --init && tflint --recursive --config "$PWD/.tflint.hcl"
uv run ruff check . && uv run ruff format --check .

# 3) Testes unitários do script de deploy (moto)
uv run pytest

# 4) Integração na LocalStack: terraform apply + deploy + conferência de objetos
docker run -d --name localstack -p 127.0.0.1:4566:4566 localstack/localstack:4.9
LOCALSTACK_ENDPOINT=http://localhost:4566 uv run pytest -m integration -v
docker stop localstack && docker rm localstack
```

### O que cada camada de teste cobre

| Camada | Ferramenta | Cobre |
|---|---|---|
| Módulo | `terraform test` + `mock_provider` (12 runs) | bucket privado, OAC, política do bucket, HTTPS, headers, trust policy OIDC, permissões sem curinga, validações |
| Exemplo | `terraform test` + `mock_provider` | modo conta real (com CDN) e modo LocalStack (sem CDN) |
| Script de deploy | pytest + moto | content-type, cache-control, sync incremental, remoção de órfãos, dry-run, invalidação, erros |
| Integração | pytest + LocalStack 4.9 | `terraform apply` real do exemplo, bloqueio público, criptografia, tags, trust policy, upload, `Content-Type`, sync incremental, `terraform destroy` |

**Limites da LocalStack gratuita:** CloudFront (distribuição, OAC e response headers
policy) não existe na versão gratuita, e a LocalStack não avalia políticas IAM nem de
bucket por padrão. Essas partes são verificadas só por `terraform validate` +
`terraform test` com `mock_provider`. Detalhes no [ADR 0002](docs/adr/0002-localstack-vs-conta-real.md).

## Checks em pull requests

Todo PR roda o workflow [`pr-checks.yml`](.github/workflows/pr-checks.yml), **sem
nenhuma credencial AWS**: `terraform fmt -check`, `terraform validate`, `tflint`,
`terraform test` (com `mock_provider`) e o scanner de IaC **Checkov 3.4.14**
(Terraform + workflows). O resultado vira **um único comentário** no PR, editado a
cada push, com a tabela de checks, os achados do Checkov e as supressões com
justificativa. O job falha se algum check falhar.

Para rodar o mesmo scanner localmente:

```bash
BC_SKIP_MAPPING=TRUE uv tool run --python 3.12 checkov==3.4.14 --config-file .checkov.yaml
```

Por que não há `terraform plan` no PR: [ADR 0003](docs/adr/0003-checks-de-pr-sem-credencial-aws.md).
Achados corrigidos e aceitos: [ADR 0004](docs/adr/0004-achados-de-seguranca-aceitos.md).

## Exemplo de uso do módulo

```hcl
module "site" {
  source = "github.com/LuizH12380/aws-static-site-terraform//modules/static-site"

  project           = "meu-blog"
  environment       = "prod"
  bucket_name       = "meu-blog-prod-7f3a9c"
  github_repository = "minha-org/meu-blog"
  github_branch     = "main"

  # Domínio próprio (opcional): certificado ACM em us-east-1
  # aliases             = ["www.example.com"]
  # acm_certificate_arn = "arn:aws:acm:us-east-1:111122223333:certificate/..."

  # Se a conta já tem o provedor OIDC do GitHub:
  # create_oidc_provider = false
  # oidc_provider_arn    = "arn:aws:iam::111122223333:oidc-provider/token.actions.githubusercontent.com"
}
```

Saídas principais: `bucket_name`, `distribution_id`, `site_url`, `deploy_role_arn`.

### Script de deploy

```bash
# Contra a LocalStack (o boto3 respeita AWS_ENDPOINT_URL)
AWS_ENDPOINT_URL=http://localhost:4566 AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test \
AWS_DEFAULT_REGION=us-east-1 uv run python scripts/deploy.py --site-dir site --bucket meu-bucket

# Saída típica
# enviado: 404.html (text/html; charset=utf-8)
# enviado: assets/favicon.svg (image/svg+xml)
# enviado: assets/styles.css (text/css; charset=utf-8)
# enviado: index.html (text/html; charset=utf-8)
# s3://meu-bucket: 4 enviado(s), 0 sem mudança, 0 apagado(s).
# Sem distribuição CloudFront informada: invalidação pulada.
```

Opções: `--distribution-id` (ou `CLOUDFRONT_DISTRIBUTION_ID`) para invalidar `/*`,
`--no-delete` para manter objetos órfãos e `--dry-run` para só mostrar o plano.
HTML vai com `Cache-Control: no-cache`; os demais arquivos com cache de 1 ano.

## Publicar numa conta real

> **Alerta de custo:** crie antes um **AWS Budget** (ex.: US$ 1/mês com alerta por
> e-mail) em *Billing > Budgets*. Destrua tudo com `terraform destroy` quando terminar.

**Pré-requisitos:** conta AWS, AWS CLI v2 autenticada com um usuário/perfil que possa
criar S3, CloudFront e IAM (ex.: `aws sso login --profile meu-perfil`), Terraform e
um fork deste repositório (a trust policy é amarrada ao nome do repositório).

1. **Configure as variáveis**

   ```bash
   cd examples/basic
   cp terraform.tfvars.example terraform.tfvars   # o arquivo .tfvars é ignorado pelo git
   # edite bucket_name (globalmente único) e github_repository = "seu-usuario/seu-fork"
   ```

2. **Aplique** (o CloudFront leva alguns minutos para ficar pronto)

   ```bash
   export AWS_PROFILE=meu-perfil
   terraform init
   terraform plan -out tfplan
   terraform apply tfplan
   terraform output
   ```

   Se der erro dizendo que o provedor OIDC já existe, use
   `create_oidc_provider = false` e `oidc_provider_arn = "<ARN existente>"`.

3. **Cadastre as variáveis do repositório** (não são segredos):

   ```bash
   gh variable set AWS_ROLE_ARN               --body "$(terraform output -raw deploy_role_arn)"
   gh variable set SITE_BUCKET                --body "$(terraform output -raw bucket_name)"
   gh variable set CLOUDFRONT_DISTRIBUTION_ID --body "$(terraform output -raw distribution_id)"
   gh variable set AWS_REGION                 --body "us-east-1"
   ```

4. **Faça o deploy** em *Actions > Deploy (conta AWS real) > Run workflow* na branch
   `main` (ou `gh workflow run deploy.yml --ref main`). Sem `AWS_ROLE_ARN` o workflow
   falha logo no primeiro passo com uma mensagem explicando o que cadastrar.

5. **Acesse** `terraform output -raw site_url`.

6. **Destrua** quando não precisar mais:

   ```bash
   terraform destroy   # o bucket precisa estar vazio, ou use force_destroy = true
   ```

**Estimativa de custo (baixo tráfego):** praticamente zero. O CloudFront tem nível
gratuito permanente (1 TB de saída e 10 milhões de requisições por mês); IAM e o
provedor OIDC não são cobrados; o S3 de um site de poucos KB custa frações de centavo
(armazenamento + requisições do deploy); até 1.000 caminhos de invalidação por mês são
grátis e o deploy usa um (`/*`). Preços e regras do nível gratuito mudam: confira a
calculadora da AWS antes.

## Estrutura de pastas

```
.
├── modules/static-site/        # módulo Terraform reutilizável
│   ├── main.tf                 # bucket privado + política
│   ├── cdn.tf                  # CloudFront, OAC, headers de segurança
│   ├── oidc.tf                 # provedor OIDC + role de deploy
│   ├── variables.tf / outputs.tf / versions.tf
│   └── tests/                  # terraform test com mock_provider
├── examples/basic/             # exemplo com flag use_localstack (+ tests/)
├── site/                       # site de exemplo (HTML/CSS próprio)
├── scripts/deploy.py           # sync para o S3 + invalidação do CloudFront
├── tests/unit/                 # pytest + moto
├── tests/integration/          # pytest + LocalStack (-m integration)
├── docs/adr/                   # decisões de arquitetura
├── openspec/                   # specs vivas e histórico de changes (OpenSpec)
└── .github/workflows/          # ci.yml e deploy.yml (manual)
```

## Decisões e especificação

- ADRs: [docs/adr/](docs/adr/README.md) — [0001 Escolha de stack](docs/adr/0001-escolha-de-stack.md),
  [0002 LocalStack vs conta real](docs/adr/0002-localstack-vs-conta-real.md)
- Especificação (OpenSpec): [openspec/](openspec/) — spec viva em
  [openspec/specs/static-site-hosting/spec.md](openspec/specs/static-site-hosting/spec.md)

## Roadmap

- [ ] Domínio próprio com Route 53 + ACM no exemplo
- [ ] Logs de acesso do CloudFront e alarme de erros 5xx
- [ ] Workflow de `terraform plan` em pull requests (também via OIDC, role só leitura)
- [ ] Ambiente de preview por pull request

## Licença

[MIT](LICENSE) © 2026 Luiz Henrique de Jesus
