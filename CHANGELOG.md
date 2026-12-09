# Changelog

Todas as mudanças relevantes deste projeto ficam registradas aqui.

O formato segue o [Keep a Changelog](https://keepachangelog.com/pt-BR/1.1.0/)
e o projeto usa [Versionamento Semântico](https://semver.org/lang/pt-BR/).

## [Não lançado]

## [0.3.0] - 2026-12-09

### Adicionado

- Bucket S3 de logs de acesso (`enable_access_logs`, padrão `true`): privado,
  SSE-S3, ciclo de vida que apaga os logs após `access_logs_retention_days`
  (padrão 90) e nome configurável (`access_logs_bucket_name`, padrão
  `<bucket_name>-logs`). Recebe os logs padrão do CloudFront (prefixo
  `cloudfront/`) e os logs de acesso do bucket de origem (prefixo `s3/`).
- Alarme CloudWatch da taxa de erros 5xx do CloudFront (`create_5xx_alarm`,
  padrão `true`), sempre em `us-east-1`, com `alarm_5xx_threshold` e
  `alarm_5xx_evaluation_periods` configuráveis.
- Notificação opcional do alarme: `alarm_email` cria tópico SNS com assinatura
  por e-mail; `alarm_sns_topic_arn` reaproveita um tópico existente.
- Saídas `access_logs_bucket_name`, `alarm_5xx_arn` e `alarm_topic_arn` no
  módulo e no `examples/basic`, que também expõe as novas variáveis.
- ADR 0005 e testes (`terraform test` e integração na LocalStack) para os
  recursos novos.

### Alterado

- Removidas as supressões do Checkov `CKV_AWS_86` (logs do CloudFront) e
  `CKV_AWS_18` (logs do bucket de origem), agora atendidas. O bucket de logs e o
  tópico SNS têm supressões próprias justificadas (ADR 0004 atualizado).
- O provider do `examples/basic` aponta CloudWatch e SNS para a LocalStack no
  modo `use_localstack`.

## [0.2.0] - 2026-12-07

### Adicionado

- Workflow `pr-checks.yml`: em todo pull request roda `terraform fmt -check`,
  `terraform validate`, `tflint`, `terraform test` (com `mock_provider`) e o
  Checkov 3.4.14, sem nenhuma credencial AWS, e publica um comentário-resumo único
  no PR (editado a cada push). O job falha se algum check falhar.
- `scripts/pr_report.py` (só biblioteca padrão) que monta o comentário a partir
  dos resultados dos passos e do JSON do Checkov, com testes em pytest.
- `.checkov.yaml` e passo do Checkov também no `ci.yml`.
- Variável `noncurrent_version_expiration_days` (padrão 30) no módulo.
- ADR 0003 (checks de PR sem credencial AWS) e ADR 0004 (achados do Checkov).
- Spec OpenSpec `pr-quality-checks`.
- `CHANGELOG.md`, `SECURITY.md`, Dependabot e templates de issue e PR.

### Alterado

- O bucket ganhou regra de ciclo de vida: versões não atuais expiram após
  `noncurrent_version_expiration_days` e uploads multipart incompletos são
  abortados após 7 dias (corrige o achado `CKV2_AWS_61`).
- Achados do Checkov não corrigidos ficaram suprimidos no próprio recurso com
  justificativa (`checkov:skip=<ID>:<motivo>`).
- README com badges, destaques, saídas reais e fluxo dos checks de PR.

## [0.1.0] - 2026-12-07

### Adicionado

- Módulo `modules/static-site`: bucket S3 privado (Block Public Access,
  `BucketOwnerEnforced`, SSE-S3, versionamento), CloudFront com Origin Access
  Control, `redirect-to-https`, response headers policy (HSTS, CSP etc.).
- Provedor OIDC do GitHub (opcional) e IAM role de deploy restrita ao
  repositório e à branch, com permissões mínimas.
- Exemplo `examples/basic` com a flag `use_localstack`.
- `scripts/deploy.py`: sync para o S3 com `Content-Type`/`Cache-Control` e
  invalidação do CloudFront.
- Testes: `terraform test` com `mock_provider`, pytest + moto e integração na
  LocalStack 4.9.
- CI (`ci.yml`) e workflow manual de deploy (`deploy.yml`) via OIDC.
- ADRs 0001 e 0002 e spec OpenSpec `static-site-hosting`.

[Não lançado]: https://github.com/LuizH12380/aws-static-site-terraform/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/LuizH12380/aws-static-site-terraform/releases/tag/v0.3.0
[0.2.0]: https://github.com/LuizH12380/aws-static-site-terraform/releases/tag/v0.2.0
[0.1.0]: https://github.com/LuizH12380/aws-static-site-terraform/tree/560ab0a
