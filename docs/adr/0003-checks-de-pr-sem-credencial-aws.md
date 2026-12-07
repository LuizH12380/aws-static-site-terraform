# ADR 0003 — Checks de pull request sem credencial AWS

- **Status:** Aceito
- **Data:** 2026-12-07

## Contexto

Queremos que todo pull request receba um resumo de qualidade e segurança do
Terraform (formatação, validação, lint, testes e scanner de IaC) num comentário,
sem que o revisor precise abrir logs. O projeto não tem conta nem credencial AWS
(ADR 0002), então o workflow de PR não pode depender de `terraform plan` contra a
AWS real. Também era preciso escolher um scanner de IaC.

## Decisão

1. **Testes com `mock_provider` em vez de `plan`.** O workflow `pr-checks.yml`
   roda `terraform fmt -check`, `validate`, `tflint` e `terraform test` (com
   `mock_provider "aws"`) no módulo e no exemplo. Não há `terraform plan` no PR:
   - contra a AWS real exigiria uma role OIDC só leitura e uma conta;
   - contra a LocalStack gratuita o plano seria **parcial** (o exemplo desliga o
     CloudFront nesse modo), o que mostraria ao revisor um diff que não é o de
     produção;
   - o `apply` real na LocalStack já roda em todo PR no job de integração do
     `ci.yml`, então um `plan` lá não acrescentaria cobertura.
2. **Checkov 3.4.14** como scanner, instalado do PyPI com versão fixada por
   `uv tool run` (mesma ferramenta do resto do projeto), sem action de terceiros.
   Roda com `--skip-download` e `BC_SKIP_MAPPING=TRUE`: nada é enviado à
   plataforma comercial e a varredura leva segundos. Cobre `terraform` e
   `github_actions`.
3. **Comentário único e idempotente.** `scripts/pr_report.py` (só biblioteca
   padrão, testado com pytest) gera o Markdown a partir de `steps.<id>.outcome` e
   do JSON do Checkov; o workflow procura o comentário do `github-actions[bot]`
   com o marcador `<!-- pr-checks:aws-static-site-terraform -->` e o edita, ou
   cria um novo. O resumo também vai para o *job summary*.
4. **Gate no fim:** cada check usa `continue-on-error` para que todos rodem e
   apareçam no comentário; o último passo falha o job se algum não passou.

## Alternativas consideradas

- **`terraform plan` na LocalStack no PR:** descartado pelos motivos do item 1.
- **Trivy (`trivy config`):** cobre as mesmas regras de Terraform, mas a forma
  mais comum de usar no CI é uma action de terceiros (exigiria fixar por SHA e
  acompanhar o projeto) ou baixar e verificar um binário. O Checkov se instala
  do PyPI com versão fixada pelo `uv`, já usado no projeto, e tem supressão
  inline com motivo obrigatório no texto (`checkov:skip=<ID>:<motivo>`).
- **Action pronta de comentário fixo** (ex.: *sticky comment*): resolveria o
  comentário único, mas adiciona outra dependência com `pull-requests: write`;
  o `gh api` já vem no runner.

## Consequências

- Revisores veem em um só lugar o que passou e quais achados de segurança
  existem ou foram aceitos (com justificativa).
- PRs vindos de forks não recebem comentário (token só leitura); o resumo fica
  no *job summary*.
- O CloudFront real continua só exercitado numa conta real; o PR não mostra o
  diff de infraestrutura que seria aplicado lá.
- A versão do Checkov precisa ser atualizada manualmente (variável
  `CHECKOV_VERSION` nos workflows); regras novas podem gerar achados novos.
