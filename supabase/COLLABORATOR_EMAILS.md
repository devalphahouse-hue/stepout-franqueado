# Acesso da colaboradora por e-mail

Em **Acesso > Cadastrar colaboradora**, a responsável informa somente nome e e-mail.
O servidor cria uma senha provisória e envia o acesso pelo Resend, com o link
`https://franqueado.stepout.com.br` e o layout responsivo do Step Out.
No primeiro login, a tela de criação de senha pessoal bloqueia a navegação até
concluir a troca. As restrições financeiras da colaboradora continuam vigentes.

## Garantias

- A senha não é aceita do cliente, retornada pela API, gravada em tabelas ou registrada em logs.
- A derivação usa a chave existente `PURCHASE_CREDENTIAL_KEY` com finalidade e identificador exclusivos. Não rotacionar essa chave enquanto existirem primeiros acessos pendentes.
- A ativação do acesso insere uma única tarefa de envio na mesma transação.
- Um envio aceito retorna `email_status: sent`; falhas temporárias retornam `pending` e o cron tenta novamente automaticamente. O painel informa o destinatário e o estado real.
- A chave de idempotência é estável. Leases impedem que workers enviem simultaneamente a mesma tarefa. Envios ambíguos além da janela de 23 horas exigem revisão.
- Novas tentativas nunca redefinem a senha. Uma senha pessoal já definida é preservada.
- Contas antigas não recebem uma senha provisória nova nem são incluídas em disparos retroativos.
- A fila e a RPC de reserva são acessíveis apenas pelo servidor; a função de cadastro mantém a validação da responsável pela franquia.

## Publicação

1. Aplicar `20261217174701_collaborator_access_email.sql`.
2. Publicar `collaborator-email-worker`, `purchase-access` e `create-franchise-collaborator`.
3. Instalar `functions/collaborator-email-worker/schedule.sql`, que reutiliza o segredo de worker já configurado no Vault.
4. Publicar o painel do franqueado.

As funções usam os segredos existentes `RESEND_API_KEY`, `PURCHASE_EMAIL_FROM`,
`PURCHASE_CREDENTIAL_KEY` e `PURCHASE_MAIL_WORKER_SECRET`.
Não substituir o segredo do worker nem a chave de derivação ao publicar este fluxo.

## Validação

`npm test` em `supabase/tests` verifica o cadastro, permissões, fila, idempotência,
falhas de envio e troca da senha provisória, junto às regressões de pagamentos e turmas.
O teste publicado usa um destinatário de testes `delivered+...@resend.dev`; as contas
temporárias são removidas ao final. A aceitação pelo Resend é distinta da chegada
de uma mensagem a uma caixa de e-mail de um cliente.
