# aws-static-site-terraform

[![CI](https://github.com/LuizH12380/aws-static-site-terraform/actions/workflows/ci.yml/badge.svg)](https://github.com/LuizH12380/aws-static-site-terraform/actions/workflows/ci.yml)
[![PR checks](https://github.com/LuizH12380/aws-static-site-terraform/actions/workflows/pr-checks.yml/badge.svg)](https://github.com/LuizH12380/aws-static-site-terraform/actions/workflows/pr-checks.yml)
[![Release](https://img.shields.io/github/v/release/LuizH12380/aws-static-site-terraform)](https://github.com/LuizH12380/aws-static-site-terraform/releases)
[![Licença: MIT](https://img.shields.io/badge/licen%C3%A7a-MIT-blue.svg)](LICENSE)
[![Terraform](https://img.shields.io/badge/Terraform-%3E%3D1.9-7B42BC?logo=terraform&logoColor=white)](https://developer.hashicorp.com/terraform)
[![AWS provider](https://img.shields.io/badge/hashicorp%2Faws-6.x-FF9900?logo=amazonwebservices&logoColor=white)](https://registry.terraform.io/providers/hashicorp/aws/latest)
[![Python](https://img.shields.io/badge/Python-3.12%2B-3776AB?logo=python&logoColor=white)](pyproject.toml)
[![Checkov](https://img.shields.io/badge/Checkov-3.4.14-4B32C3)](.checkov.yaml)
[![LocalStack](https://img.shields.io/badge/LocalStack-4.9-1D63ED)](docs/adr/0002-localstack-vs-conta-real.md)

Hospedagem de **site estático na AWS** com **S3 privado + CloudFront (Origin Access
Control)**, HTTPS, cabeçalhos de segurança, **logs de acesso e alarme de erros 5xx**
e **deploy pelo GitHub Actions sem chave
fixa** (OIDC + IAM role restrita ao repositório e à branch `main`). Tudo em
**Terraform**, num módulo reutilizável (`modules/static-site`) com um exemplo
pronto (`examples/basic`).

> Projeto de portfólio. Nenhum recurso é criado numa conta AWS real: os testes rodam
> com `mock_provider` do Terraform, com moto e contra a LocalStack 4.9. O passo a
> passo para usar numa conta real está [mais abaixo](#publicar-numa-conta-real).

## Destaques

- **S3 privado + CloudFront com OAC**, HTTPS obrigatório e cabeçalhos de segurança (HSTS, CSP).
- **Deploy sem chave fixa:** GitHub Actions → OIDC → IAM role restrita ao repositório e à `main`.
- **Observabilidade barata e opcional:** logs de acesso do CloudFront e do S3 num bucket
  próprio com retenção, e alarme CloudWatch da taxa de erros 5xx com aviso por e-mail (SNS).
- **IaC testada sem AWS:** 29 runs de `terraform test` com `mock_provider`, pytest + moto e
  `terraform apply` real na LocalStack 4.9 no CI.
- **Checks em todo PR com comentário-resumo:** fmt, validate, tflint, testes e **Checkov**;
  0 achados abertos, 3 corrigidos e 14 aceitos com justificativa no código
  ([exemplo no PR #1](https://github.com/LuizH12380/aws-static-site-terraform/pull/1)).
- **Spec-driven:** requisitos em [OpenSpec](openspec/specs/) e decisões em [ADRs](docs/adr/README.md).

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

    CF -- "logs padrão<br/>cloudfront/" --> LG[(S3 de logs<br/>retenção N dias)]
    S3 -- "server access logs<br/>s3/" --> LG
    CF -. "5xxErrorRate" .-> AL[Alarme CloudWatch<br/>us-east-1]
    AL -. "opcional" .-> SNS[SNS → e-mail]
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
| `aws_s3_bucket.logs` + ACL, política e ciclo de vida (`enable_access_logs`) | bucket `<bucket_name>-logs` privado, SSE-S3; recebe os logs do CloudFront (`cloudfront/`) e do bucket de origem (`s3/`); apaga após `access_logs_retention_days` |
| `aws_cloudwatch_metric_alarm` (`create_5xx_alarm`) | `AWS/CloudFront` `5xxErrorRate` > `alarm_5xx_threshold`% em `us-east-1`, sem dados = OK |
| `aws_sns_topic` + assinatura (opcional, `alarm_email`) | aviso por e-mail ao disparar e ao normalizar; ou use `alarm_sns_topic_arn` |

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

# 2) Lint e scanner de segurança
terraform fmt -check -recursive
tflint --init && tflint --recursive --config "$PWD/.tflint.hcl"
uv run ruff check . && uv run ruff format --check .
BC_SKIP_MAPPING=TRUE uv tool run --python 3.12 checkov==3.4.14 --config-file .checkov.yaml

# 3) Testes unitários do script de deploy (moto)
uv run pytest

# 4) Integração na LocalStack: terraform apply + deploy + conferência de objetos
docker run -d --name localstack -p 127.0.0.1:4566:4566 localstack/localstack:4.9
LOCALSTACK_ENDPOINT=http://localhost:4566 uv run pytest -m integration -v
docker stop localstack && docker rm localstack
```

Saída real do `terraform test` do módulo (execução local, Terraform 1.17.3):

```text
tests/static_site.tftest.hcl... in progress
  run "bucket_privado"... pass
  run "oac_e_https"... pass
  run "cabecalhos_de_seguranca"... pass
  run "politica_do_bucket"... pass
  run "trust_policy_oidc"... pass
  run "permissoes_minimas_de_deploy"... pass
  run "provedor_oidc_existente"... pass
  run "somente_s3_sem_cdn_e_sem_oidc"... pass
  run "sem_cdn_role_nao_invalida"... pass
  run "repositorio_invalido"... pass
  run "oidc_exige_repositorio"... pass
  run "aliases_exigem_certificado"... pass
  run "ciclo_de_vida_padrao"... pass
  run "ciclo_de_vida_personalizado"... pass
  run "ciclo_de_vida_invalido"... pass
  run "logs_de_acesso_padrao"... pass
  run "logs_de_acesso_personalizados"... pass
  run "logs_de_acesso_desligados"... pass
  run "logs_sem_cdn_so_do_s3"... pass
  run "retencao_de_logs_invalida"... pass
  run "nome_do_bucket_de_logs_longo_demais"... pass
  run "alarme_5xx_padrao"... pass
  run "alarme_5xx_com_email"... pass
  run "alarme_5xx_com_topico_existente"... pass
  run "alarme_5xx_desligado"... pass
  run "alarme_5xx_sem_cdn"... pass
  run "limite_do_alarme_invalido"... pass
  run "email_do_alarme_invalido"... pass
  run "topico_do_alarme_fora_de_us_east_1"... pass
tests/static_site.tftest.hcl... tearing down
tests/static_site.tftest.hcl... pass

Success! 29 passed, 0 failed.
```

### O que cada camada de teste cobre

| Camada | Ferramenta | Cobre |
|---|---|---|
| Módulo | `terraform test` + `mock_provider` (29 runs) | bucket privado, ciclo de vida, OAC, política do bucket, HTTPS, headers, trust policy OIDC, permissões sem curinga, logs de acesso, alarme 5xx e SNS, validações |
| Exemplo | `terraform test` + `mock_provider` | modo conta real (com CDN, logs e alarme), alarme com e-mail sem logs e modo LocalStack (sem CDN) |
| Script de deploy | pytest + moto | content-type, cache-control, sync incremental, remoção de órfãos, dry-run, invalidação, erros |
| Relatório do PR | pytest | leitura do JSON do Checkov, contagens, supressões sem motivo, marcador do comentário, limite de achados |
| Segurança de IaC | Checkov 3.4.14 | regras de Terraform e de GitHub Actions; supressões só com justificativa |
| Integração | pytest + LocalStack 4.9 | `terraform apply` real do exemplo, bloqueio público, criptografia, ciclo de vida, tags, trust policy, bucket de logs (ACL, política, retenção) e logging do bucket de origem, upload, `Content-Type`, sync incremental, `terraform destroy` |

**Limites da LocalStack gratuita:** CloudFront (distribuição, OAC e response headers
policy) não existe na versão gratuita, por isso o `logging_config` da distribuição e o
alarme 5xx (que depende dela) são verificados só com `mock_provider`; a LocalStack não avalia políticas IAM nem de
bucket por padrão. Essas partes são verificadas só por `terraform validate` +
`terraform test` com `mock_provider`. Detalhes no [ADR 0002](docs/adr/0002-localstack-vs-conta-real.md).

## Checks em pull requests

Todo PR roda o workflow [`pr-checks.yml`](.github/workflows/pr-checks.yml), **sem
nenhuma credencial AWS**: `terraform fmt -check`, `terraform validate`, `tflint`,
`terraform test` (com `mock_provider`) e o scanner de IaC **Checkov 3.4.14**
(Terraform + workflows). O resultado vira **um único comentário** no PR, editado a
cada push, com a tabela de checks, os achados do Checkov e as supressões com
justificativa. O job falha se algum check falhar.

```mermaid
flowchart LR
    PR([push no PR]) --> W[pr-checks.yml<br/>sem credencial AWS]
    W --> F[fmt -check] & V[validate] & L[tflint] & T[terraform test<br/>mock_provider] & C[Checkov 3.4.14]
    F & V & L & T & C --> R[scripts/pr_report.py<br/>Markdown]
    R --> S[job summary]
    R --> K{comentário com<br/>marcador existe?}
    K -- sim --> E[edita o comentário]
    K -- não --> N[cria o comentário]
    R --> G[gate: falha se algum check falhou]
```

Trecho real do comentário publicado no [PR #1](https://github.com/LuizH12380/aws-static-site-terraform/pull/1)
depois do segundo push (no primeiro, com um desalinhamento proposital, a linha do
`terraform fmt` aparecia como `❌ failure` e o job falhava; o mesmo comentário foi editado):

```markdown
**✅ Todos os checks passaram** no commit `81c6a47`.

| Check | Resultado |
|---|---|
| terraform fmt | ✅ success |
| terraform validate | ✅ success |
| tflint | ✅ success |
| terraform test | ✅ success |
| checkov | ✅ success |

### Checkov (IaC)

Checkov 3.4.14: **240** aprovados, **0** falhos, **9** suprimidos.
```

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

  # Observabilidade (v0.3.0) — ligada por padrão, desligue para custo zero:
  # enable_access_logs         = true   # bucket meu-blog-prod-7f3a9c-logs
  # access_logs_retention_days = 90
  # create_5xx_alarm           = true
  # alarm_5xx_threshold        = 5      # % de respostas 5xx (média de 5 min)
  alarm_email = "voce@example.com"      # cria tópico SNS; confirme o e-mail recebido
}
```

Saídas principais: `bucket_name`, `distribution_id`, `site_url`, `deploy_role_arn`,
`access_logs_bucket_name`, `alarm_5xx_arn` e `alarm_topic_arn`.

### Logs de acesso e alarme de erros 5xx

| Variável | Padrão | O que faz | Custo |
|---|---|---|---|
| `enable_access_logs` | `true` | cria o bucket de logs e liga os logs padrão do CloudFront e os logs de acesso do bucket de origem | entrega gratuita; só armazenamento S3 (centavos em baixo tráfego) |
| `access_logs_bucket_name` | `null` | nome do bucket de logs (nulo = `<bucket_name>-logs`) | — |
| `access_logs_retention_days` | `90` | dias até apagar os logs | menos dias, menos armazenamento |
| `create_5xx_alarm` | `true` | alarme da taxa de erros 5xx (só com `create_cdn = true`) | US$ 0,10/mês fora dos 10 alarmes gratuitos |
| `alarm_5xx_threshold` / `alarm_5xx_evaluation_periods` | `5` / `3` | dispara com média > 5% em 3 períodos seguidos de 5 min | — |
| `alarm_email` | `null` | cria tópico SNS com assinatura por e-mail | 1.000 e-mails/mês gratuitos |
| `alarm_sns_topic_arn` | `null` | usa um tópico SNS existente em `us-east-1` | — |

O alarme e o tópico são criados sempre em **`us-east-1`** (argumento `region` do
provider AWS 6.x), onde o CloudFront publica as métricas, qualquer que seja a região
do provider. Os logs do CloudFront exigem ACL no bucket de destino; por isso o bucket
de logs usa `BucketOwnerPreferred` (o do site continua sem ACL). Decisões no
[ADR 0005](docs/adr/0005-logs-de-acesso-e-alarme-5xx.md).

### Script de deploy

```bash
# Contra a LocalStack (o boto3 respeita AWS_ENDPOINT_URL)
AWS_ENDPOINT_URL=http://localhost:4566 AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test \
AWS_DEFAULT_REGION=us-east-1 uv run python scripts/deploy.py --site-dir site --bucket meu-bucket

```

Saída real contra a LocalStack 4.9 (primeiro deploy e, em seguida, um segundo sem mudanças):

```text
enviado: 404.html (text/html; charset=utf-8)
enviado: assets/favicon.svg (image/svg+xml)
enviado: assets/styles.css (text/css; charset=utf-8)
enviado: index.html (text/html; charset=utf-8)
s3://meu-bucket: 4 enviado(s), 0 sem mudança, 0 apagado(s).
Sem distribuição CloudFront informada: invalidação pulada.

s3://meu-bucket: 0 enviado(s), 4 sem mudança, 0 apagado(s).
Sem distribuição CloudFront informada: invalidação pulada.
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
calculadora da AWS antes. Logs de acesso e alarme 5xx (ligados por padrão) somam o
armazenamento dos logs e, se a conta já usa os 10 alarmes gratuitos, US$ 0,10/mês;
desligue com `enable_access_logs = false` e `create_5xx_alarm = false`.

## Estrutura de pastas

```
.
├── modules/static-site/        # módulo Terraform reutilizável
│   ├── main.tf                 # bucket privado + política
│   ├── cdn.tf                  # CloudFront, OAC, headers de segurança
│   ├── oidc.tf                 # provedor OIDC + role de deploy
│   ├── logs.tf                 # bucket de logs de acesso (CloudFront + S3)
│   ├── alarms.tf               # alarme 5xx (us-east-1) + SNS opcional
│   ├── variables.tf / outputs.tf / versions.tf
│   └── tests/                  # terraform test com mock_provider
├── examples/basic/             # exemplo com flag use_localstack (+ tests/)
├── site/                       # site de exemplo (HTML/CSS próprio)
├── scripts/deploy.py           # sync para o S3 + invalidação do CloudFront
├── scripts/pr_report.py        # monta o comentário-resumo dos checks de PR
├── tests/unit/                 # pytest + moto
├── tests/integration/          # pytest + LocalStack (-m integration)
├── docs/adr/                   # decisões de arquitetura
├── openspec/                   # specs vivas e histórico de changes (OpenSpec)
├── .checkov.yaml               # configuração do scanner de IaC
└── .github/                    # workflows (ci, pr-checks, deploy manual), dependabot, templates
```

## Decisões e especificação

- ADRs: [docs/adr/](docs/adr/README.md) — [0001 Escolha de stack](docs/adr/0001-escolha-de-stack.md),
  [0002 LocalStack vs conta real](docs/adr/0002-localstack-vs-conta-real.md),
  [0003 Checks de PR sem credencial AWS](docs/adr/0003-checks-de-pr-sem-credencial-aws.md),
  [0004 Achados do Checkov](docs/adr/0004-achados-de-seguranca-aceitos.md),
  [0005 Logs de acesso e alarme 5xx](docs/adr/0005-logs-de-acesso-e-alarme-5xx.md)
- Especificação (OpenSpec): [openspec/](openspec/) — specs vivas em
  [static-site-hosting](openspec/specs/static-site-hosting/spec.md) e
  [pr-quality-checks](openspec/specs/pr-quality-checks/spec.md)
- Histórico de versões: [CHANGELOG.md](CHANGELOG.md) · Segurança: [SECURITY.md](SECURITY.md)

## Roadmap

- [x] Checks de PR (fmt, validate, tflint, test, Checkov) com comentário-resumo — v0.2.0
- [x] Ciclo de vida do bucket (expira versões antigas) — v0.2.0
- [x] Logs de acesso do CloudFront e alarme de erros 5xx (remove as supressões `CKV_AWS_86`/`CKV_AWS_18`) — v0.3.0
- [ ] `terraform plan` contra uma conta real no PR (role OIDC só leitura), quando houver conta
- [ ] Domínio próprio com Route 53 + ACM no exemplo
- [ ] Ambiente de preview por pull request

## Licença

[MIT](LICENSE) © 2026 Luiz Henrique de Jesus
