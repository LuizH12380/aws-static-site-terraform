# pr-quality-checks Specification

## Purpose

Dar a cada pull request um resumo de qualidade e segurança do Terraform (formatação, validação, lint, testes com `mock_provider` e scanner de IaC) num único comentário, sem nenhuma credencial AWS, e garantir que todo achado do scanner seja corrigido ou aceito com justificativa.

## Requirements

### Requirement: Checks de IaC em pull requests sem credencial AWS
O repositório SHALL ter um workflow disparado em `pull_request` que execute `terraform fmt -check`, `terraform validate`, `tflint`, `terraform test` e o scanner Checkov em versão fixada, sem usar nenhuma credencial AWS.

#### Scenario: PR aberto contra a main
- **WHEN** um pull request é aberto ou recebe um novo commit
- **THEN** o workflow roda os cinco checks, mesmo que um deles falhe antes dos outros

#### Scenario: Nenhuma credencial AWS
- **WHEN** o workflow de PR é executado
- **THEN** ele não pede token OIDC (`id-token`) nem lê segredos AWS, e os testes usam `mock_provider`

### Requirement: Comentário-resumo único no PR
O workflow MUST publicar no pull request um único comentário em Markdown, identificado por um marcador HTML oculto, com o resultado de cada check, a contagem de achados do Checkov (aprovados, falhos e suprimidos), a lista de achados falhos e o link para a execução; em novos pushes o mesmo comentário MUST ser atualizado em vez de duplicado.

#### Scenario: Primeiro push do PR
- **WHEN** o workflow termina e não existe comentário com o marcador
- **THEN** um comentário novo é criado com a tabela de checks e o resumo do Checkov

#### Scenario: Push seguinte
- **WHEN** o workflow termina e já existe comentário do bot com o marcador
- **THEN** esse comentário é editado e nenhum comentário novo é criado

#### Scenario: Achado do scanner
- **WHEN** o Checkov reporta uma verificação falha
- **THEN** o comentário lista o ID da regra, o recurso e o arquivo com as linhas

#### Scenario: Supressão sem justificativa
- **WHEN** uma verificação foi suprimida sem motivo
- **THEN** o comentário marca essa supressão como "sem justificativa"

### Requirement: Gate do PR
O job SHALL falhar quando qualquer check não terminar com sucesso, depois de publicar o comentário.

#### Scenario: Um check falha
- **WHEN** `terraform fmt -check` falha e os demais passam
- **THEN** o comentário mostra o fmt como falho e o job termina com falha

### Requirement: Achados de segurança tratados
Todo achado do Checkov no código Terraform MUST ser corrigido ou suprimido no próprio recurso com justificativa escrita (`checkov:skip=<ID>:<motivo>`), de modo que a varredura da branch principal termine sem verificações falhas.

#### Scenario: Varredura da main
- **WHEN** o Checkov fixado roda na branch principal
- **THEN** o resultado tem zero verificações falhas e toda supressão tem motivo
