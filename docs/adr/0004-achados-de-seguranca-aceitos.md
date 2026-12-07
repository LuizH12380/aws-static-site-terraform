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

**Aceitos** (suprimidos com `#checkov:skip=<ID>:<motivo>` no recurso)

| Regra | Recurso | Motivo |
|---|---|---|
| `CKV_AWS_68` WAF na distribuição | CloudFront | WAF custa a partir de ~US$ 5/mês + regras; site estático sem formulário nem backend. |
| `CKV2_AWS_47` WAF com regra Log4j | CloudFront | Depende do WAF; não há backend Java. |
| `CKV_AWS_86` logs de acesso | CloudFront | Exige bucket extra com ACL ou entrega via CloudWatch; está no roadmap. |
| `CKV_AWS_310` failover de origem | CloudFront | Exige segundo bucket em outra região; o S3 Standard é projetado para 99,99% de disponibilidade. |
| `CKV_AWS_374` restrição geográfica | CloudFront | Site público para qualquer país. |
| `CKV_AWS_18` logs de acesso | S3 | O bucket só é lido pelo CloudFront via OAC; os logs úteis são os do CloudFront. |
| `CKV_AWS_144` replicação entre regiões | S3 | Dobra o custo; o conteúdo é reconstruível a partir do Git. |
| `CKV_AWS_145` SSE-KMS | S3 | Conteúdo público; SSE-S3 basta. KMS exigiria chave paga e grant ao CloudFront. |
| `CKV2_AWS_62` notificações de eventos | S3 | Nenhum consumidor de eventos do bucket. |

## Alternativas consideradas

- **Implementar tudo (WAF, KMS, replicação, logs):** deixaria o scanner sem
  supressões, mas transformaria um site de custo quase zero em algo de vários
  dólares por mês, sem ganho real para conteúdo público.
- **Lista de `skip-check` global no `.checkov.yaml`:** mais curta, mas a
  justificativa ficaria longe do recurso e valeria para qualquer recurso novo.

## Consequências

- `checkov` termina com 0 falhas; o comentário do PR lista as 9 supressões com
  o motivo, e uma supressão sem motivo aparece como "sem justificativa".
- Quem usar o módulo em produção com dados sensíveis deve reavaliar WAF, logs e
  KMS (o README aponta para este ADR).
