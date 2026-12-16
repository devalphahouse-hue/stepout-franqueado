begin;
alter table public.turmas add column tipo_turma text not null default 'recorrente'
  constraint turmas_tipo_turma_check check (tipo_turma in ('recorrente','pontual'));
comment on column public.turmas.tipo_turma is 'Recorrente mantém a agenda semanal; pontual gera uma única aula na data de início.';
CREATE OR REPLACE FUNCTION public.cria_aula(p_turma_id uuid)
 RETURNS SETOF "Aulas"
 LANGUAGE plpgsql
 SECURITY DEFINER
AS $function$DECLARE
    /* Dados da turma */
    v_tipo text;
    v_modulo_nivel   text;
    v_professor      uuid;
    v_franquia       uuid;
    v_data_inicio    date;
    v_agenda         jsonb[];

    /* Variáveis de data/hora da aula */
    v_next_date      date;
    v_horario_inicio time;
    v_horario_fim    time;
    v_dia_int        int;
    v_found          boolean := false;
    rec              jsonb;      -- registro da agenda
    i                int;
    v_aula_id        uuid;       -- id da aula inserida
    v_convidados     uuid[];     -- roster atual da turma (aluno_turmas)
BEGIN
    ------------------------------------------------------------------
    -- 1️⃣  Busca os dados da turma
    ------------------------------------------------------------------
    SELECT
        modulo_nivel_turma,
        professor_responsavel,
        id_franquia,
        data_inicio,
        agenda_aulas, tipo_turma
    INTO
        v_modulo_nivel,
        v_professor,
        v_franquia,
        v_data_inicio,
        v_agenda, v_tipo
    FROM public.turmas
    WHERE id = p_turma_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Turma % não encontrada', p_turma_id;
    END IF;

    ------------------------------------------------------------------
    -- 2️⃣  Procura a primeira combinação (data + horário) que coincida
    --     com a agenda da turma (até 7 dias depois da data de início)
    ------------------------------------------------------------------
    IF v_tipo = 'pontual' THEN
        -- A reposição usa exatamente a data escolhida, inclusive no mesmo dia.
        v_next_date := v_data_inicio;
        v_horario_inicio := (v_agenda[1]->>'horarioInicio')::time;
        v_horario_fim := (v_agenda[1]->>'horarioFinal')::time;
        v_found := true;
    ELSE
    FOR i IN 1..7 LOOP
        v_next_date := v_data_inicio + i;                     -- próximo dia
        v_dia_int   := EXTRACT(DOW FROM v_next_date)::int;   -- 0 = domingo

        FOREACH rec IN ARRAY v_agenda LOOP
            IF (
                CASE rec->>'dia'
                    WHEN 'Domingo' THEN 0
                    WHEN 'Segunda' THEN 1
                    WHEN 'Terça'   THEN 2
                    WHEN 'Quarta'  THEN 3
                    WHEN 'Quinta'  THEN 4
                    WHEN 'Sexta'   THEN 5
                    WHEN 'Sábado'  THEN 6
                    ELSE -1
                END
            ) = v_dia_int THEN

                v_horario_inicio := (rec->>'horarioInicio')::time;
                v_horario_fim    := (rec->>'horarioFinal')::time;
                v_found := true;
                EXIT;                 -- sai do FOREACH
            END IF;
        END LOOP;

        IF v_found THEN
            EXIT;                     -- sai do FOR i
        END IF;
    END LOOP;

    END IF;

    IF NOT v_found THEN
        RAISE EXCEPTION 'Agenda não contém dia compatível para a turma %', p_turma_id;
    END IF;

    ------------------------------------------------------------------
    -- 3️⃣  Roster atual da turma (fonte canônica: aluno_turmas)
    ------------------------------------------------------------------
    SELECT COALESCE(array_agg(user_id ORDER BY created_at), ARRAY[]::uuid[])
    INTO v_convidados
    FROM public.aluno_turmas
    WHERE turma_id = p_turma_id;

    ------------------------------------------------------------------
    -- 4️⃣  Insere a aula (fuso "America/Sao_Paulo") e captura o id gerado
    ------------------------------------------------------------------
    -- Serialize generation for the same class across both scheduling RPCs.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended('stepout:scheduled-lesson:' || p_turma_id::text, 0)
    );

    IF v_tipo = 'pontual' THEN
        -- Mesmo após reagendamento/conclusão, repetir a chamada não cria outra aula.
        SELECT a.id INTO v_aula_id FROM public."Aulas" a
        WHERE a.turma = p_turma_id ORDER BY a.created_at, a.id LIMIT 1;
        IF FOUND THEN
            RETURN QUERY SELECT a.* FROM public."Aulas" a WHERE a.id = v_aula_id;
            RETURN;
        END IF;
    END IF;

    SELECT a.id INTO v_aula_id
    FROM public."Aulas" a
    WHERE a.turma = p_turma_id
      AND a.datetimeinicio_aula = ((v_next_date + v_horario_inicio) AT TIME ZONE 'America/Sao_Paulo')
    ORDER BY a.created_at ASC NULLS LAST, a.id
    LIMIT 1;

    IF FOUND THEN
        RETURN QUERY SELECT a.* FROM public."Aulas" a WHERE a.id = v_aula_id;
        RETURN;
    END IF;

    INSERT INTO public."Aulas" (
        nivel_inicio,
        status_aula,
        professor_responsavel,
        turma,
        franquia,
        datetimeinicio_aula,
        datetime_terminoaula,
        alunos_convidados
    )
    VALUES (
        v_modulo_nivel,
        'Aguardando Planning',
        v_professor,
        p_turma_id,
        v_franquia,
        (v_next_date + v_horario_inicio) AT TIME ZONE 'America/Sao_Paulo',
        (v_next_date + v_horario_fim)    AT TIME ZONE 'America/Sao_Paulo',
        v_convidados
    )
    RETURNING id INTO v_aula_id;

    ------------------------------------------------------------------
    -- 5️⃣  Devolve o registro completo da aula recém-criada
    ------------------------------------------------------------------
    RETURN QUERY
    SELECT a.*
    FROM public."Aulas" a
    WHERE a.id = v_aula_id;
END;$function$
;
CREATE OR REPLACE FUNCTION public.cria_aula_com_data(turma_uuid uuid, data_str text)
 RETURNS SETOF "Aulas"
 LANGUAGE plpgsql
AS $function$DECLARE
    /* Dados da turma */
    v_modulo_nivel   text;
    v_professor      uuid;
    v_franquia       uuid;
    v_agenda         jsonb[];

    /* Âncora em horário local (America/Sao_Paulo) */
    v_anchor_local       timestamp;

    /* Candidatos */
    v_candidate_date     date;
    v_dow                int;

    /* Melhor slot encontrado */
    v_best_start_local   timestamp;
    v_best_end_local     timestamp;
    v_best_found         boolean := false;

    /* Iteradores */
    rec                  jsonb;
    i                    int;

    /* Auxiliares agenda */
    t_ini                time;
    t_fim                time;
    start_local          timestamp;
    end_local            timestamp;

    /* Aula criada */
    v_aula_id            uuid;

    /* Roster atual da turma (aluno_turmas) */
    v_convidados         uuid[];
BEGIN
    -- Sucesso sem próxima aula: compatível com os dois clientes de planning.
    IF EXISTS (SELECT 1 FROM public.turmas
               WHERE id = turma_uuid AND tipo_turma = 'pontual') THEN
        RETURN;
    END IF;
    ------------------------------------------------------------------
    -- 1) Converte a data_str (ISO) para horário local (America/Sao_Paulo)
    ------------------------------------------------------------------
    v_anchor_local := (data_str::timestamptz AT TIME ZONE 'America/Sao_Paulo');

    ------------------------------------------------------------------
    -- 2) Busca dados da turma
    ------------------------------------------------------------------
    SELECT
        modulo_nivel_turma,
        professor_responsavel,
        id_franquia,
        agenda_aulas
    INTO
        v_modulo_nivel,
        v_professor,
        v_franquia,
        v_agenda
    FROM public.turmas
    WHERE id = turma_uuid;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Turma % não encontrada', turma_uuid;
    END IF;

    ------------------------------------------------------------------
    -- 3) Procura o PRÓXIMO slot da agenda
    --    Sempre começa a partir do dia seguinte (i = 1)
    ------------------------------------------------------------------
    FOR i IN 1..28 LOOP
        v_candidate_date := (v_anchor_local::date) + i;
        v_dow            := EXTRACT(DOW FROM v_candidate_date)::int;

        v_best_start_local := NULL;
        v_best_end_local   := NULL;

        FOREACH rec IN ARRAY v_agenda LOOP
            IF (
                CASE rec->>'dia'
                    WHEN 'Domingo' THEN 0
                    WHEN 'Segunda' THEN 1
                    WHEN 'Terça'   THEN 2
                    WHEN 'Quarta'  THEN 3
                    WHEN 'Quinta'  THEN 4
                    WHEN 'Sexta'   THEN 5
                    WHEN 'Sábado'  THEN 6
                    ELSE -1
                END
            ) = v_dow THEN
                t_ini := (rec->>'horarioInicio')::time;
                t_fim := (rec->>'horarioFinal')::time;

                start_local := v_candidate_date + t_ini;
                end_local   := v_candidate_date + t_fim;

                IF v_best_start_local IS NULL OR start_local < v_best_start_local THEN
                    v_best_start_local := start_local;
                    v_best_end_local   := end_local;
                END IF;
            END IF;
        END LOOP;

        IF v_best_start_local IS NOT NULL THEN
            v_best_found := true;
            EXIT;
        END IF;
    END LOOP;

    IF NOT v_best_found THEN
        RAISE EXCEPTION 'Não há horário na agenda após % (America/Sao_Paulo) para a turma %',
            v_anchor_local, turma_uuid;
    END IF;

    ------------------------------------------------------------------
    -- 4) Roster atual da turma (fonte canônica: aluno_turmas)
    ------------------------------------------------------------------
    SELECT COALESCE(array_agg(user_id ORDER BY created_at), ARRAY[]::uuid[])
    INTO v_convidados
    FROM public.aluno_turmas
    WHERE turma_id = turma_uuid;

    ------------------------------------------------------------------
    -- 5) Insere a aula no banco
    ------------------------------------------------------------------
    -- Serialize generation for the same class across both scheduling RPCs.
    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended('stepout:scheduled-lesson:' || turma_uuid::text, 0)
    );

    SELECT a.id INTO v_aula_id
    FROM public."Aulas" a
    WHERE a.turma = turma_uuid
      AND a.datetimeinicio_aula = (v_best_start_local AT TIME ZONE 'America/Sao_Paulo')
    ORDER BY a.created_at ASC NULLS LAST, a.id
    LIMIT 1;

    IF FOUND THEN
        RETURN QUERY SELECT a.* FROM public."Aulas" a WHERE a.id = v_aula_id;
        RETURN;
    END IF;

    INSERT INTO public."Aulas" (
        nivel_inicio,
        status_aula,
        professor_responsavel,
        turma,
        franquia,
        datetimeinicio_aula,
        datetime_terminoaula,
        alunos_convidados
    )
    VALUES (
        v_modulo_nivel,
        'Aguardando Planning',
        v_professor,
        turma_uuid,
        v_franquia,
        (v_best_start_local AT TIME ZONE 'America/Sao_Paulo'),
        (v_best_end_local   AT TIME ZONE 'America/Sao_Paulo'),
        v_convidados
    )
    RETURNING id INTO v_aula_id;

    ------------------------------------------------------------------
    -- 6) Retorna a aula criada
    ------------------------------------------------------------------
    RETURN QUERY
    SELECT a.* FROM public."Aulas" a WHERE a.id = v_aula_id;
END;$function$
;

-- Cadastro atômico: mantém o vínculo original do aluno e adiciona a reposição.
create or replace function public.criar_turma_pontual(
  p_turma_id uuid, p_nome text, p_data date, p_modulo text,
  p_professor uuid, p_franquia uuid, p_inicio time, p_fim time,
  p_alunos uuid[] default array[]::uuid[]
) returns jsonb language plpgsql security definer
set search_path = public, pg_temp as $$
declare
  actor public.users%rowtype;
  lesson_id uuid;
begin
  select * into actor from public.users where id = auth.uid();
  if not found or actor.deleted_at is not null or actor.role is null
     or actor.role::text not in ('franquia','admin') then
    raise exception 'Cadastro não autorizado' using errcode='42501';
  end if;
  if p_franquia is null or (actor.role::text <> 'admin' and
      (actor.id_franquia is null or actor.id_franquia is distinct from p_franquia)) then
    raise exception 'Franquia não autorizada' using errcode='42501';
  end if;
  if p_turma_id is null or nullif(btrim(p_nome),'') is null
     or nullif(btrim(p_modulo),'') is null or p_data is null
     or p_data < (now() at time zone 'America/Sao_Paulo')::date
     or p_inicio is null or p_fim is null or p_fim <= p_inicio then
    raise exception 'Informe nome, módulo, data e horários válidos' using errcode='22023';
  end if;
  perform 1 from public.users where id=p_professor and role::text='professor'
    and deleted_at is null and id_franquia=p_franquia;
  if not found then raise exception 'Professor não disponível nesta franquia' using errcode='22023'; end if;
  if exists(select 1 from unnest(coalesce(p_alunos,array[]::uuid[])) s(id)
     where not exists(select 1 from public.meta_alunos m join public.users u on u.id=m.user_id
       where m.user_id=s.id and m.franquia_id=p_franquia
         and u.role::text='aluno' and u.deleted_at is null)) then
    raise exception 'Aluno não disponível nesta franquia' using errcode='22023';
  end if;
  perform pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended('stepout:scheduled-lesson:' || p_turma_id::text,0));
  if exists(select 1 from public.turmas where id=p_turma_id) then
    if not exists(select 1 from public.turmas where id=p_turma_id
                  and id_franquia=p_franquia and tipo_turma='pontual' and deleted_at is null) then
      raise exception 'Identificador de turma indisponível' using errcode='22023';
    end if;
    select id into lesson_id from public."Aulas" where turma=p_turma_id order by created_at,id limit 1;
    return jsonb_build_object('turma_id',p_turma_id,'aula_id',lesson_id);
  end if;
  insert into public.turmas(id,nome_da_turma,data_inicio,modulo_nivel_turma,
    professor_responsavel,id_franquia,tipo_turma,agenda_aulas)
  values(p_turma_id,btrim(p_nome),p_data,btrim(p_modulo),p_professor,p_franquia,'pontual',
    array[jsonb_build_object('dia',(array['Domingo','Segunda','Terça','Quarta','Quinta','Sexta','Sábado'])
      [extract(dow from p_data)::int+1], 'horarioInicio',to_char(p_inicio,'HH24:MI'),
      'horarioFinal',to_char(p_fim,'HH24:MI'))]);
  insert into public.aluno_turmas(user_id,turma_id,franquia_id)
    select distinct s,p_turma_id,p_franquia from unnest(coalesce(p_alunos,array[]::uuid[])) s
    on conflict(user_id,turma_id) do nothing;
  select id into lesson_id from public.cria_aula(p_turma_id);
  return jsonb_build_object('turma_id',p_turma_id,'aula_id',lesson_id);
end;
$$;
revoke all on function public.criar_turma_pontual(uuid,text,date,text,uuid,uuid,time,time,uuid[]) from public,anon,authenticated;
grant execute on function public.criar_turma_pontual(uuid,text,date,text,uuid,uuid,time,time,uuid[]) to authenticated,service_role;
notify pgrst, 'reload schema';

commit;
