# Proposta: checks de qualidade e segurança em pull requests, com comentário-resumo

## Por quê

Hoje o `ci.yml` roda lint e testes, mas quem revisa um pull request precisa abrir
os logs do Actions para saber o que passou, e nenhum scanner de segurança de IaC
olha o Terraform. Queremos que cada PR receba, sem nenhuma credencial AWS, um
resumo objetivo: formatação, validação, lint, testes do Terraform e achados de
segurança, num único comentário que se atualiza a cada push.

## O que muda

- Novo workflow `.github/workflows/pr-checks.yml` (evento `pull_request`) que roda
  `terraform fmt -check`, `terraform validate`, `tflint`, `terraform test`
  (com `mock_provider`) e o **Checkov** em versão fixada.
- Novo script `scripts/pr_report.py` (só biblioteca padrão) que monta o comentário
  em Markdown a partir do resultado de cada passo e do JSON do Checkov.
- O workflow cria ou atualiza **um único** comentário no PR (marcador HTML oculto)
  e também grava o resumo no *job summary*; o job falha se algum check falhar.
- Configuração `.checkov.yaml` na raiz (frameworks, sem chamadas à plataforma).
- Achados do Checkov: o que faz sentido é corrigido (regra de ciclo de vida no
  bucket para expirar versões antigas e uploads incompletos); o resto é
  suprimido no próprio recurso com justificativa (`checkov:skip=<ID>:<motivo>`).
- ADR 0003 (checks de PR sem credencial: `mock_provider` em vez de `plan`,
  Checkov em vez de Trivy) e ADR 0004 (achados de segurança aceitos).

## Fora de escopo

- `terraform plan` contra uma conta AWS real (exigiria role OIDC só leitura).
- Comentário em PRs vindos de forks (o token deles é só leitura; o resumo fica
  no *job summary*).
- WAF, logs de acesso e replicação entre regiões (justificados no ADR 0004).

## Impacto

- Capability nova: `pr-quality-checks`.
- Capability alterada: `static-site-hosting` (ciclo de vida do bucket).
