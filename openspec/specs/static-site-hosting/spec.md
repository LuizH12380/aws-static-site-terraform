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
