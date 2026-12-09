# static-site-hosting Specification

## Purpose

Hospedar um site estático na AWS com bucket S3 privado servido apenas pelo CloudFront (Origin Access Control), HTTPS obrigatório, cabeçalhos de segurança e deploy pelo GitHub Actions via OIDC, sem credenciais de longa duração e com IAM de menor privilégio.

## Requirements

### Requirement: Bucket de origem privado
O módulo SHALL criar o bucket de origem com todo acesso público bloqueado, propriedade de objetos `BucketOwnerEnforced`, criptografia no servidor e as tags padrão `project`, `env` e `managed-by=terraform`.

#### Scenario: Bloqueio de acesso público
- **WHEN** o módulo é aplicado com valores padrão
- **THEN** `block_public_acls`, `block_public_policy`, `ignore_public_acls` e `restrict_public_buckets` ficam todos `true`

#### Scenario: Tags padrão
- **WHEN** o módulo é aplicado com `project = "demo"` e `environment = "dev"`
- **THEN** o bucket recebe as tags `project=demo`, `env=dev` e `managed-by=terraform`

### Requirement: Leitura do bucket só pelo CloudFront via OAC
Quando a CDN estiver habilitada, o módulo MUST criar um Origin Access Control do tipo `s3` com assinatura `always` e uma política de bucket que permita `s3:GetObject` apenas ao principal `cloudfront.amazonaws.com` condicionado ao ARN da própria distribuição, negando qualquer requisição sem TLS.

#### Scenario: Política do bucket restrita à distribuição
- **WHEN** o módulo é aplicado com `create_cdn = true`
- **THEN** a política do bucket contém um `Allow` de `s3:GetObject` em `<bucket>/*` para `cloudfront.amazonaws.com` com `AWS:SourceArn` igual ao ARN da distribuição

#### Scenario: Acesso sem TLS negado
- **WHEN** o módulo é aplicado
- **THEN** a política do bucket contém um `Deny` de `s3:*` quando `aws:SecureTransport` é `false`

### Requirement: Entrega por HTTPS com cabeçalhos de segurança
A distribuição CloudFront SHALL redirecionar HTTP para HTTPS e anexar uma response headers policy com HSTS, `X-Content-Type-Options`, `X-Frame-Options: DENY`, `Referrer-Policy` e Content-Security-Policy.

#### Scenario: Redirecionamento para HTTPS
- **WHEN** um visitante acessa o site por HTTP
- **THEN** a distribuição responde com redirecionamento para HTTPS (`viewer_protocol_policy = redirect-to-https`)

#### Scenario: HSTS habilitado
- **WHEN** a distribuição responde a uma requisição
- **THEN** a resposta inclui `Strict-Transport-Security` com `max-age` de pelo menos um ano

### Requirement: Deploy pelo GitHub Actions via OIDC sem chave fixa
O módulo SHALL criar uma IAM role de deploy cuja trust policy só aceita `sts:AssumeRoleWithWebIdentity` vindo do provedor OIDC do GitHub com `aud = sts.amazonaws.com` e `sub = repo:<owner>/<repo>:ref:refs/heads/<branch>`, e cujas permissões se limitam a listar o bucket, ler/gravar/apagar objetos dele e invalidar a própria distribuição.

#### Scenario: Trust policy restrita ao repositório e à branch
- **WHEN** o módulo é aplicado com `github_repository = "exemplo/site"` e `github_branch = "main"`
- **THEN** a trust policy exige `token.actions.githubusercontent.com:sub` igual a `repo:exemplo/site:ref:refs/heads/main` com `StringEquals`

#### Scenario: Repositório inválido rejeitado
- **WHEN** `github_repository` não segue o formato `owner/repo`
- **THEN** o plano falha na validação da variável

### Requirement: Script de deploy sincroniza e invalida
O script de deploy MUST enviar todos os arquivos da pasta do site para o bucket com `Content-Type` e `Cache-Control` corretos, remover objetos que não existem mais localmente e, quando receber o ID da distribuição, criar uma invalidação de `/*`.

#### Scenario: Upload com content-type
- **WHEN** o script envia `index.html` e `styles.css`
- **THEN** os objetos ficam com `Content-Type` `text/html; charset=utf-8` e `text/css; charset=utf-8`

#### Scenario: Remoção de órfãos
- **WHEN** o bucket contém `antigo.html` que não existe na pasta local
- **THEN** o script apaga `antigo.html` do bucket

#### Scenario: Invalidação do CloudFront
- **WHEN** o script recebe `--distribution-id`
- **THEN** cria uma invalidação com o caminho `/*`

### Requirement: Ciclo de vida das versões do bucket
O módulo SHALL configurar uma regra de ciclo de vida no bucket de origem que expire versões não atuais após `noncurrent_version_expiration_days` dias (padrão 30) e aborte uploads multipart incompletos após 7 dias.

#### Scenario: Valores padrão
- **WHEN** o módulo é aplicado com valores padrão
- **THEN** o bucket tem uma regra habilitada que expira versões não atuais após 30 dias e aborta multipart incompleto após 7 dias

#### Scenario: Retenção personalizada
- **WHEN** o módulo é aplicado com `noncurrent_version_expiration_days = 90`
- **THEN** as versões não atuais expiram após 90 dias

#### Scenario: Valor inválido
- **WHEN** `noncurrent_version_expiration_days` é menor que 1
- **THEN** o plano falha com erro de validação

### Requirement: Logs de acesso em bucket próprio
Quando `enable_access_logs` for `true` (padrão), o módulo SHALL criar um bucket S3 de logs privado, com criptografia SSE-S3 e regra de ciclo de vida que apaga objetos após `access_logs_retention_days` dias (padrão 90), e SHALL enviar para ele os logs padrão do CloudFront (prefixo `cloudfront/`) e os logs de acesso do bucket de origem (prefixo `s3/`).

#### Scenario: Logs ligados por padrão
- **WHEN** o módulo é aplicado com valores padrão
- **THEN** existe um bucket `<bucket_name>-logs` com bloqueio de acesso público, a distribuição tem `logging_config` apontando para ele com prefixo `cloudfront/` e o bucket de origem tem logging com prefixo `s3/`

#### Scenario: Retenção dos logs
- **WHEN** o módulo é aplicado com `access_logs_retention_days = 30`
- **THEN** o bucket de logs tem uma regra habilitada que expira objetos após 30 dias

#### Scenario: Logs desligados
- **WHEN** o módulo é aplicado com `enable_access_logs = false`
- **THEN** nenhum bucket de logs é criado e nem a distribuição nem o bucket de origem têm logging

### Requirement: Alarme de taxa de erros 5xx
Quando `create_5xx_alarm` for `true` (padrão) e a CDN existir, o módulo SHALL criar um alarme CloudWatch em `us-east-1` sobre a métrica `5xxErrorRate` (namespace `AWS/CloudFront`, dimensões `DistributionId` e `Region=Global`) que dispara quando a média passa de `alarm_5xx_threshold` por cento. As notificações SHALL ir para um tópico SNS criado quando `alarm_email` for informado e/ou para `alarm_sns_topic_arn`.

#### Scenario: Alarme padrão sem notificação
- **WHEN** o módulo é aplicado com valores padrão
- **THEN** existe um alarme em `us-east-1` sobre `5xxErrorRate` da distribuição com limite 5 e sem ações, e nenhum tópico SNS é criado

#### Scenario: Notificação por e-mail
- **WHEN** o módulo é aplicado com `alarm_email = "ops@example.com"`
- **THEN** é criado um tópico SNS com assinatura `email` para esse endereço e o alarme o usa em `alarm_actions` e `ok_actions`

#### Scenario: Tópico existente
- **WHEN** o módulo é aplicado com `alarm_sns_topic_arn` informado
- **THEN** o alarme usa esse ARN nas ações e nenhum tópico é criado

#### Scenario: Sem CDN ou alarme desligado
- **WHEN** `create_cdn = false` ou `create_5xx_alarm = false`
- **THEN** nenhum alarme é criado

#### Scenario: Limite inválido
- **WHEN** `alarm_5xx_threshold` está fora do intervalo (0, 100]
- **THEN** o plano falha com erro de validação
