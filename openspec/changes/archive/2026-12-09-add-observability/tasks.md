# Tarefas

## 1. Logs de acesso
- [x] 1.1 Escrever `terraform test` para o bucket de logs, `logging_config` e `aws_s3_bucket_logging`
- [x] 1.2 Implementar o bucket de logs e ligar os logs no CloudFront e no bucket de origem
- [x] 1.3 Remover as supressões `CKV_AWS_86`/`CKV_AWS_18` e justificar as do bucket de logs

## 2. Alarme 5xx
- [x] 2.1 Escrever `terraform test` para o alarme (padrão, desligado, e-mail, tópico existente, validação)
- [x] 2.2 Implementar alarme CloudWatch e tópico SNS opcional

## 3. Exemplo, integração e documentação
- [x] 3.1 Expor as variáveis no `examples/basic` e testar
- [x] 3.2 Teste de integração na LocalStack para o bucket de logs
- [x] 3.3 ADR 0005, ADR 0004 atualizado, README e CHANGELOG
