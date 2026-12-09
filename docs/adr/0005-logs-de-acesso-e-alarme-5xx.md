# ADR 0005 — Logs de acesso e alarme de erros 5xx

- **Status:** Aceito
- **Data:** 2026-12-09

## Contexto

Até a v0.2.0 o site não guardava registro de acesso e nada avisava se o
CloudFront começasse a devolver erros 5xx. O ADR 0004 aceitava `CKV_AWS_86`
(logs do CloudFront) e `CKV_AWS_18` (logs do bucket S3) como pendência do
roadmap. O projeto precisa continuar com custo quase zero e sem conta AWS nos
testes.

## Decisão

1. **Bucket de logs próprio** (`<bucket_name>-logs` ou `access_logs_bucket_name`),
   privado, SSE-S3 e com ciclo de vida que apaga os logs após
   `access_logs_retention_days` (padrão 90). Recebe:
   - os **logs padrão (legado) do CloudFront** via `logging_config`, prefixo
     `cloudfront/`, sem cookies;
   - os **logs de acesso do bucket de origem** via `aws_s3_bucket_logging`,
     prefixo `s3/`, autorizados por política de bucket para
     `logging.s3.amazonaws.com` com `aws:SourceArn` do bucket de origem.
2. O logging padrão do CloudFront **exige ACL** no bucket de destino:
   `BucketOwnerPreferred` e `FULL_CONTROL` para a conta canônica
   `awslogsdelivery`. A ACL fica só no bucket de logs; o bucket do site continua
   com `BucketOwnerEnforced`.
3. **Alarme CloudWatch** na métrica `AWS/CloudFront` `5xxErrorRate`
   (dimensões `DistributionId` e `Region=Global`), média em períodos de 5 min,
   acima de `alarm_5xx_threshold` (padrão 5%) por `alarm_5xx_evaluation_periods`
   (padrão 3) períodos; sem dados não dispara (`notBreaching`).
4. Alarme e tópico ficam **sempre em `us-east-1`** com o argumento `region` por
   recurso do provider AWS 6.x, porque o CloudFront só publica métricas lá. Não é
   preciso um segundo provider nem `configuration_aliases` no módulo.
5. **SNS opcional**: `alarm_email` cria tópico + assinatura `email`;
   `alarm_sns_topic_arn` reaproveita um tópico existente. Sem nenhum dos dois o
   alarme existe sem ações (aparece no console).
6. Tudo liga/desliga por variável (`enable_access_logs`, `create_5xx_alarm`),
   ambos ligados por padrão porque o custo é desprezível.

## Alternativas consideradas

- **CloudFront standard logging v2** (entrega pelo CloudWatch Logs, sem ACL):
  mais moderno, mas cobrado por GB entregue e não reconhecido pelo
  `CKV_AWS_86`, que olha só `logging_config`.
- **Logs em tempo real (Kinesis):** custo por shard/hora, exagero para o caso.
- **Provider com alias `us-east-1` passado ao módulo:** funcionaria, mas obriga
  todo chamador a declarar dois providers; o argumento `region` do 6.x resolve
  dentro do módulo.
- **Tópico SNS com a chave gerenciada `alias/aws/sns`:** o CloudWatch não
  consegue publicar nele (a política da chave gerenciada não pode ser alterada),
  e uma CMK custaria US$ 1/mês. Supressão `CKV_AWS_26` justificada.

## Consequências

- `CKV_AWS_86` e `CKV_AWS_18` passam a ser atendidos e saem das supressões.
- O bucket de logs traz supressões próprias, justificadas no recurso:
  `CKV_AWS_18` (seria um ciclo), `CKV_AWS_21` (logs não precisam de versões),
  `CKV_AWS_144` (replicação), `CKV_AWS_145` (logs do S3 exigem SSE-S3),
  `CKV2_AWS_62` (eventos) e `CKV2_AWS_65` (ACL exigida pelo CloudFront);
  o tópico SNS traz `CKV_AWS_26`.
- Custo estimado: armazenamento dos logs no S3 (centavos para baixo tráfego) e
  US$ 0,10/mês pelo alarme se a conta já usa os 10 alarmes gratuitos; e-mails do
  SNS são gratuitos até 1.000/mês.
- Na LocalStack gratuita (sem CloudFront) a integração prova o bucket de logs, a
  ACL e o logging do bucket de origem; o alarme e o `logging_config` são
  validados só com `terraform test` (`mock_provider`).
