## ADDED Requirements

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
