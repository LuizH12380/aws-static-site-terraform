## ADDED Requirements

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
