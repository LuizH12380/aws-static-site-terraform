# ADR 0004 — Achados do Checkov corrigidos e aceitos

- **Status:** Aceito
- **Data:** 2026-12-07

## Contexto

A primeira varredura do Checkov 3.4.14 (`terraform` + `github_actions`)
encontrou 10 verificações falhas no módulo `static-site` e nenhuma nos workflows.
Cada achado precisa ser corrigido ou aceito com justificativa escrita no
próprio recurso, para que a branch principal fique com zero falhas sem esconder
nada.

## Decisão

**Corrigido**

| Regra | O que mudou |
|---|---|
| `CKV2_AWS_61` (ciclo de vida no bucket) | `aws_s3_bucket_lifecycle_configuration`: versões não atuais expiram após `noncurrent_version_expiration_days` (padrão 30) e multipart incompleto é abortado após 7 dias. Com versionamento ligado, cada deploy deixava versões antigas para sempre. |
| `CKV_AWS_86` (logs do CloudFront) | v0.3.0: `logging_config` para o bucket de logs (ADR 0005). |
| `CKV_AWS_18` (logs do bucket S3) | v0.3.0: `aws_s3_bucket_logging` para o bucket de logs (ADR 0005). |

**Aceitos** (suprimidos com `#checkov:skip=<ID>:<motivo>` no recurso)

| Regra | Recurso | Motivo |
|---|---|---|
| `CKV_AWS_68` WAF na distribuição | CloudFront | WAF custa a partir de ~US$ 5/mês + regras; site estático sem formulário nem backend. |
| `CKV2_AWS_47` WAF com regra Log4j | CloudFront | Depende do WAF; não há backend Java. |
| `CKV_AWS_310` failover de origem | CloudFront | Exige segundo bucket em outra região; o S3 Standard é projetado para 99,99% de disponibilidade. |
| `CKV_AWS_374` restrição geográfica | CloudFront | Site público para qualquer país. |
| `CKV_AWS_144` replicação entre regiões | S3 | Dobra o custo; o conteúdo é reconstruível a partir do Git. |
| `CKV_AWS_145` SSE-KMS | S3 | Conteúdo público; SSE-S3 basta. KMS exigiria chave paga e grant ao CloudFront. |
| `CKV2_AWS_62` notificações de eventos | S3 | Nenhum consumidor de eventos do bucket. |

## Alternativas consideradas

- **Implementar tudo (WAF, KMS, replicação, logs):** deixaria o scanner sem
  supressões, mas transformaria um site de custo quase zero em algo de vários
  dólares por mês, sem ganho real para conteúdo público.
- **Lista de `skip-check` global no `.checkov.yaml`:** mais curta, mas a
  justificativa ficaria longe do recurso e valeria para qualquer recurso novo.

> **Atualização (v0.3.0, 2026-12-09):** `CKV_AWS_86` e `CKV_AWS_18` deixaram
> de ser aceitos e foram corrigidos (tabela acima). As supressões novas do bucket
> de logs e do tópico SNS estão no [ADR 0005](0005-logs-de-acesso-e-alarme-5xx.md).

## Consequências

- `checkov` termina com 0 falhas; o comentário do PR lista as supressões (9 na v0.2.0, 7 nos recursos originais a partir da v0.3.0) com
  o motivo, e uma supressão sem motivo aparece como "sem justificativa".
- Quem usar o módulo em produção com dados sensíveis deve reavaliar WAF, logs e
  KMS (o README aponta para este ADR).
