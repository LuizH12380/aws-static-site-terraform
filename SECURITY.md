# Política de segurança

## Versões suportadas

Só a versão mais recente (branch `main` e a última release) recebe correções.

## Como reportar uma vulnerabilidade

Não abra uma issue pública. Use o
[reporte privado de vulnerabilidades do GitHub](https://github.com/LuizH12380/aws-static-site-terraform/security/advisories/new)
com a descrição, os passos para reproduzir e o impacto esperado. A resposta
inicial vem em até 7 dias.

## Escopo e práticas

- Este projeto não guarda credenciais: o deploy usa OIDC e os testes usam
  credenciais falsas (`test`/`test`) contra a LocalStack ou provider simulado.
- Todo pull request passa pelo Checkov; achados aceitos ficam justificados no
  código e no [ADR 0004](docs/adr/0004-achados-de-seguranca-aceitos.md).
- Se você usar o módulo numa conta real com dados sensíveis, reavalie WAF, logs
  de acesso e SSE-KMS (aceitos aqui por custo).
