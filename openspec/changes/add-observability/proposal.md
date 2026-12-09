# Proposta: logs de acesso e alarme de erros 5xx

## Por quê

Hoje o site não guarda nenhum registro de acesso e ninguém fica sabendo se o
CloudFront passar a devolver erros 5xx (ex.: política do bucket quebrada num
`apply`). As supressões `CKV_AWS_86` (logs do CloudFront) e `CKV_AWS_18` (logs
do bucket S3) estavam no ADR 0004 como pendência do roadmap.

## O que muda

- Novo bucket S3 de logs (privado, SSE-S3, ciclo de vida que apaga logs após
  `access_logs_retention_days`), criado quando `enable_access_logs = true`
  (padrão). Ele recebe:
  - os logs padrão do CloudFront (`logging_config`, prefixo `cloudfront/`);
  - os logs de acesso do bucket de origem (`aws_s3_bucket_logging`, prefixo `s3/`).
- Alarme CloudWatch na métrica `5xxErrorRate` da distribuição (namespace
  `AWS/CloudFront`, sempre em `us-east-1`), criado quando `create_5xx_alarm = true`
  (padrão) e a CDN existe. Limite e períodos configuráveis.
- Notificação opcional: `alarm_email` cria um tópico SNS com assinatura por
  e-mail; `alarm_sns_topic_arn` usa um tópico já existente.
- Remoção das supressões `CKV_AWS_86` e `CKV_AWS_18`; o bucket de logs ganha as
  suas próprias supressões justificadas.
- Exemplo `examples/basic` expõe as novas variáveis; README documenta custo.
- ADR 0005 com as decisões (logging legado com ACL, região do alarme, SNS).

## Fora de escopo

- Logs em tempo real (Kinesis) e CloudFront standard logging v2 (CloudWatch
  Logs delivery).
- Dashboards e consultas no Athena.

## Impacto

- Capability alterada: `static-site-hosting` (dois requisitos novos).
- Sem quebra: quem não quiser os recursos novos desliga por variável.
