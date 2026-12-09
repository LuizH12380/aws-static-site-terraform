# Design: add-observability

## Fluxo

```
Visitante --> CloudFront --(logging_config, prefixo cloudfront/)--+
                  |                                               v
                  +--> métrica 5xxErrorRate --> alarme ----> SNS (opcional)
S3 de origem --(aws_s3_bucket_logging, prefixo s3/)------> S3 de logs
                                                           (lifecycle: N dias)
```

## Decisões

1. **Logging padrão (legado) do CloudFront** via `logging_config`: entrega
   gratuita, paga-se só o armazenamento. Exige ACL habilitada no bucket de destino
   (`BucketOwnerPreferred`) com `FULL_CONTROL` para a conta `awslogsdelivery`.
   A alternativa (logging v2 via CloudWatch Logs delivery) não usa ACL, mas é
   cobrada por GB e o Checkov `CKV_AWS_86` só reconhece `logging_config`.
2. **Um único bucket de logs** para CloudFront e S3, separados por prefixo.
   Os logs do bucket de origem entram por política de bucket para
   `logging.s3.amazonaws.com` com `aws:SourceArn` do bucket de origem.
3. **Nome do bucket de logs**: `access_logs_bucket_name` ou, se nulo,
   `<bucket_name>-logs` (com validação do tamanho).
4. **Alarme sempre em `us-east-1`** usando o argumento `region` por recurso do
   provider AWS 6.x: as métricas do CloudFront só existem lá, qualquer que seja
   a região do provider.
5. **SNS opcional.** Sem e-mail nem tópico, o alarme existe sem ações (visível no
   console). O tópico criado usa a criptografia padrão do SNS: com a chave
   gerenciada `alias/aws/sns` o CloudWatch não consegue publicar (supressão
   `CKV_AWS_26` justificada).
6. **Testes**: `terraform test` com `mock_provider` cobre os recursos novos;
   a integração na LocalStack confere o bucket de logs e o logging do bucket de
   origem (o CloudFront e o CloudWatch do alarme ficam fora, como antes).
