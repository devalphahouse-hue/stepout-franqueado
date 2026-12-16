const {test,before,beforeEach,after}=require('node:test');
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const {PGlite}=require('@electric-sql/pglite');
const id=n=>`00000000-0000-0000-0000-${String(n).padStart(12,'0')}`;
let db;
before(async()=>{
  db=new PGlite();
  await db.exec(`create role anon; create role authenticated; create role service_role;
    create schema auth;
    create function auth.uid() returns uuid language sql as $$select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid$$;
    create table users(id uuid primary key,role text,id_franquia uuid,deleted_at timestamptz);
    create table turmas(id uuid primary key default gen_random_uuid(),nome_da_turma text,data_inicio date,
      modulo_nivel_turma text,agenda_aulas jsonb[],professor_responsavel uuid,id_franquia uuid,deleted_at timestamptz);
    create table aluno_turmas(user_id uuid,turma_id uuid,franquia_id uuid,created_at timestamptz default now(),unique(user_id,turma_id));
    create table meta_alunos(user_id uuid,turma uuid,franquia_id uuid);
    create table "Aulas"(id uuid primary key default gen_random_uuid(),created_at timestamptz default now(),
      nivel_inicio text,status_aula text,professor_responsavel uuid,turma uuid,franquia uuid,
      datetimeinicio_aula timestamptz,datetime_terminoaula timestamptz,alunos_convidados uuid[]);
    create unique index lesson_slot on "Aulas"(turma,datetimeinicio_aula);
  `);
  const migration=fs.readdirSync(path.join(__dirname,'../migrations')).find(f=>f.endsWith('_turma_pontual.sql'));
  assert(migration,'migration must be included');
  await db.exec(fs.readFileSync(path.join(__dirname,'../migrations',migration),'utf8'));
});
beforeEach(async()=>{
  await db.exec('truncate users,turmas,aluno_turmas,meta_alunos,"Aulas";');
  await db.query(`select set_config('request.jwt.claim.sub',$1,false)`,[id(1)]);
  await db.query(`insert into users values($1,'franquia',$4,null),($2,'professor',$4,null),($3,'aluno',$4,null),($5,'franquia',$6,null)`,[id(1),id(2),id(3),id(10),id(8),id(11)]);
  await db.query(`insert into turmas(id,nome_da_turma,data_inicio,modulo_nivel_turma,agenda_aulas,professor_responsavel,id_franquia)
    values($1,'Original','2099-01-05','Módulo 1',array['{"dia":"Segunda","horarioInicio":"19:00","horarioFinal":"20:00"}'::jsonb],$2,$3)`,[id(20),id(2),id(10)]);
  await db.query('insert into meta_alunos values($1,$2,$3)',[id(3),id(20),id(10)]);
  await db.query('insert into aluno_turmas(user_id,turma_id,franquia_id) values($1,$2,$3)',[id(3),id(20),id(10)]);
});
after(async()=>db.close());
async function create(overrides={}){
  const p={turma:id(21),nome:'Reposição',data:'2099-01-06',modulo:'Módulo 1',professor:id(2),franquia:id(10),inicio:'19:00',fim:'20:00',alunos:[id(3)],...overrides};
  return (await db.query(`select criar_turma_pontual($1,$2,$3,$4,$5,$6,$7,$8,$9) result`,Object.values(p))).rows[0].result;
}
async function lessons(turma=id(21)){return (await db.query('select *,datetimeinicio_aula::text inicio,datetime_terminoaula::text fim from "Aulas" where turma=$1 order by datetimeinicio_aula',[turma])).rows;}
test('Pontual creates exactly the selected date and local time, not next week',async()=>{
  await create();const a=await lessons();assert.equal(a.length,1);
  assert.equal(a[0].datetimeinicio_aula.toISOString(),'2099-01-06T22:00:00.000Z');
  assert.equal(a[0].datetime_terminoaula.toISOString(),'2099-01-06T23:00:00.000Z');
  assert.deepEqual(a[0].alunos_convidados,[id(3)]);assert.equal(a[0].status_aula,'Aguardando Planning');
});
test('Planning completion never creates a subsequent lesson for pontual, including retries',async()=>{
  await create();
  await db.query(`update "Aulas" set status_aula='Planning Concluído' where turma=$1`,[id(21)]);
  for(let i=0;i<3;i++)assert.equal((await db.query('select * from cria_aula_com_data($1,$2)',[id(21),'2099-01-06T22:00:00Z'])).rows.length,0);
  assert.equal((await lessons()).length,1);
});
test('Repeat registration and initial lesson RPCs return same IDs',async()=>{
  const a=await create();assert.deepEqual(await create(),a);
  assert.equal((await db.query('select id from cria_aula($1)',[id(21)])).rows[0].id,a.aula_id);
  assert.equal((await lessons()).length,1);
});
test('Rescheduling and finishing a pontual preserves history without regenerating',async()=>{
  const a=await create();await db.query(`update "Aulas" set datetimeinicio_aula='2099-01-08T22:00:00Z',status_aula='Finalizada' where id=$1`,[a.aula_id]);
  await db.query('select * from cria_aula_com_data($1,$2)',[id(21),'2099-01-08T22:00:00Z']);
  assert.equal((await db.query('select id from cria_aula($1)',[id(21)])).rows[0].id,a.aula_id);
  const rows=await lessons();assert.equal(rows.length,1);assert.equal(rows[0].status_aula,'Finalizada');
});
test('Original enrolment, primary class and weekly schedule remain unchanged',async()=>{
  const before=(await db.query('select * from turmas where id=$1',[id(20)])).rows;
  await create();assert.deepEqual((await db.query('select * from turmas where id=$1',[id(20)])).rows,before);
  assert.equal((await db.query('select turma from meta_alunos')).rows[0].turma,id(20));
  assert.deepEqual((await db.query('select turma_id from aluno_turmas order by turma_id')).rows.map(r=>r.turma_id),[id(20),id(21)]);
});
test('Existing classes default to recorrente and continue weekly after planning',async()=>{
  assert.equal((await db.query('select tipo_turma from turmas')).rows[0].tipo_turma,'recorrente');
  const a=(await db.query('select * from cria_aula($1)',[id(20)])).rows[0];
  const b=(await db.query('select * from cria_aula_com_data($1,$2)',[id(20),a.datetimeinicio_aula.toISOString()])).rows[0];
  assert.equal(+b.datetimeinicio_aula-+a.datetimeinicio_aula,7*86400000);
  await db.query('select * from cria_aula_com_data($1,$2)',[id(20),a.datetimeinicio_aula.toISOString()]);
  assert.equal((await lessons(id(20))).length,2);
});
test('Original weekly class continues even after adding a pontual for the same student',async()=>{
  await create();const a=(await db.query('select * from cria_aula($1)',[id(20)])).rows[0];
  const b=(await db.query('select * from cria_aula_com_data($1,$2)',[id(20),a.datetimeinicio_aula.toISOString()])).rows[0];
  assert.deepEqual(b.alunos_convidados,[id(3)]);assert.equal((await lessons()).length,1);
});
for(const [label,override] of [ ['inverted times',{inicio:'20:00',fim:'19:00'}],['equal times',{fim:'19:00'}],['past date',{data:'2000-01-01'}],['missing date',{data:null}],['blank name',{nome:' '}],['foreign teacher',{professor:id(8)}],['foreign student',{alunos:[id(8)]}],['foreign franchise',{franquia:id(11)}]]){
  test('Rejects '+label+' without partial class or lesson',async()=>{
    await assert.rejects(()=>create(override));assert.equal((await lessons()).length,0);
    assert.equal((await db.query('select count(*)::int n from turmas')).rows[0].n,1);
  });
}
test('Anonymous and student actors cannot register pontual',async()=>{
  for(const actor of ['',id(3)]){await db.query(`select set_config('request.jwt.claim.sub',$1,false)`,[actor]);await assert.rejects(()=>create());}
});
test('Duplicate invited students produce one enrolment',async()=>{
  await create({alunos:[id(3),id(3)]});assert.deepEqual((await lessons())[0].alunos_convidados,[id(3)]);
});
test('Empty roster is supported for later enrolment',async()=>{
  await create({alunos:[]});assert.deepEqual((await lessons())[0].alunos_convidados,[]);
});
