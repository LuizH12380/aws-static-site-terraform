# Design: static-site-hosting

## Visão geral

```
GitHub Actions --(OIDC token)--> STS AssumeRoleWithWebIdentity --> IAM role de deploy
       |                                                             |
       +-- scripts/deploy.py --(PutObject/DeleteObject)--> S3 privado
                              --(CreateInvalidation)----> CloudFront --(OAC/SigV4)--> S3
Visitante --HTTPS--> CloudFront (headers de segurança) --> S3
```

## Decisões

1. **OAC em vez de OAI.** A política do bucket concede `s3:GetObject` ao
   principal de serviço `cloudfront.amazonaws.com` com condição
   `AWS:SourceArn = <ARN da distribuição>`. Uma segunda declaração nega
   qualquer acesso com `aws:SecureTransport = false`.
2. **Políticas IAM com `jsonencode`** em vez do data source
   `aws_iam_policy_document`: assim o `terraform test` com `mock_provider`
   consegue decodificar e verificar o JSON (data sources mockados devolvem
   valores aleatórios).
3. **Trust policy OIDC:** `StringEquals` em
   `token.actions.githubusercontent.com:aud = sts.amazonaws.com` e
   `token.actions.githubusercontent.com:sub = repo:<repo>:ref:refs/heads/<branch>`.
   Nada de `StringLike` com curingas.
4. **Permissões da role de deploy:** `s3:ListBucket` no bucket;
   `s3:GetObject`, `s3:PutObject`, `s3:DeleteObject` em `bucket/*`;
   `cloudfront:CreateInvalidation` só no ARN da distribuição.
5. **Flags do módulo:** `create_cdn` e `create_github_oidc` permitem aplicar só
   parte da infraestrutura; na LocalStack gratuita o exemplo desliga só a CDN. `create_oidc_provider` evita conflito
   quando a conta já tem o provedor do GitHub (só pode existir um por URL).
6. **Cache:** política gerenciada `Managed-CachingOptimized`
   (`658327ea-f89d-4fab-a63d-7e88639e58f6`). O script de deploy define
   `Cache-Control: no-cache` para HTML e `max-age=31536000` para os demais
   arquivos, e invalida `/*` após o upload.
7. **Content-Type:** o script usa `mimetypes` com mapa próprio para extensões
   comuns e acrescenta `charset=utf-8` em tipos de texto.

8. **TLS:** com o certificado padrão `*.cloudfront.net` a AWS não permite
   escolher a versão mínima; com `acm_certificate_arn` o módulo usa
   `TLSv1.2_2021`.

## Riscos

- LocalStack não aplica políticas de bucket por padrão: a restrição de acesso
  é provada só pelos testes com mock.
- Invalidação `/*` conta como um caminho (1.000 caminhos/mês grátis).
