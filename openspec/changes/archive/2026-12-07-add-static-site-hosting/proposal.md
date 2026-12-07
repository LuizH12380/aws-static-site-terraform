# Proposta: hospedagem de site estático com S3 privado, CloudFront e deploy via OIDC

## Por quê

Precisamos de uma forma reutilizável e segura de publicar sites estáticos na
AWS: bucket nunca público, HTTPS obrigatório, cabeçalhos de segurança e deploy
pelo GitHub Actions sem access keys de longa duração. O projeto também serve
para praticar IaC, IAM de menor privilégio e CI/CD.

## O que muda

- Novo módulo Terraform `modules/static-site` com:
  - bucket S3 privado (bloqueio de acesso público, `BucketOwnerEnforced`,
    criptografia SSE-S3, versionamento);
  - distribuição CloudFront com Origin Access Control, `redirect-to-https`,
    TLS 1.2+ quando há certificado próprio e response headers policy (HSTS, CSP, etc.);
  - política do bucket que só libera `s3:GetObject` para a distribuição e nega
    acesso sem TLS;
  - provedor OIDC do GitHub (opcional) e IAM role de deploy com trust policy
    restrita a `repo:<owner>/<repo>:ref:refs/heads/main` e permissões mínimas.
- Exemplo `examples/basic` com a flag `use_localstack`.
- Site de exemplo em `site/` (HTML/CSS próprio, em português).
- Script `scripts/deploy.py` (sync + invalidação do CloudFront).
- Testes: `terraform test` com `mock_provider`, pytest + moto e integração na
  LocalStack 4.9.
- CI (`ci.yml`) e workflow manual de deploy (`deploy.yml`).

## Fora de escopo

- Domínio próprio com Route 53 e certificado ACM (o módulo aceita, mas o
  exemplo usa o domínio `*.cloudfront.net`).
- WAF, logs de acesso e múltiplos ambientes.
- Aplicar qualquer recurso numa conta AWS real.

## Impacto

- Capability nova: `static-site-hosting`.
