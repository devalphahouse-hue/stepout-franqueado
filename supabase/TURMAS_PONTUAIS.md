# Turmas pontuais e reposições

No painel do franqueado, em **Turmas > Adicionar turma**, selecione o tipo:

- **Recorrente**: usa os dias da semana e mantém a geração normal das próximas aulas.
- **Pontual / Reposição**: usa a data da aula e os horários de início e término, sem agenda semanal.

Preencha nome, módulo, professor, data e horário. Vincule os alunos desejados e salve.
A turma pontual cria uma única aula, exatamente na data escolhida, no fuso de São Paulo.
Concluir o planning, no painel do franqueado ou no app do professor, não cria outra aula.
O reagendamento continua disponível na aula. Repetir o cadastro após uma falha de rede
usa o mesmo identificador e não duplica a turma ou a aula.

As turmas já existentes recebem o tipo `recorrente`. O cadastro de uma reposição
adiciona um vínculo em `aluno_turmas`, preservando a turma principal do aluno e a
programação original. A aula concluída permanece no histórico.
Nos detalhes de uma turma pontual não é exibido o editor de agenda semanal.

## Publicação e validação

Aplicar a migração `*_turma_pontual.sql` antes de publicar o painel.
As RPCs de planning mantêm suas assinaturas; para turma pontual,
`cria_aula_com_data` retorna sucesso com lista vazia. Os clientes existentes
aceitam esse retorno, sem precisar atualizar o app do professor.

`criar_turma_pontual` valida o usuário, a franquia, o professor, os alunos,
a data e os horários antes de cadastrar turma, vínculos e aula na mesma transação.
O acesso é restrito a usuários autenticados com permissão de franquia ou admin.

Execute `node supabase/tests/pontual-class.test.cjs` para testar a data exata,
o horário, a conclusão do planning, o reagendamento, tentativas repetidas,
a preservação da matrícula original, a recorrência e as validações de acesso.
Os testes usam PostgreSQL isolado (PGlite). A verificação no banco publicado
usa registros temporários com rollback, sem manter turmas ou aulas de QA.
