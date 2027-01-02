-- Teste: a mesma pessoa em várias famílias (rodar num Postgres de teste, NUNCA no banco de produção).
-- Preparação igual à de isolamento_familias.sql. Para com erro na primeira verificação que falhar.
\set QUIET on
\set ON_ERROR_STOP on
-- usa(e-mail, família): simula o pedido do app; família nula = sem o cabeçalho x-familia
create or replace function pg_temp.usa(e text, f text default null) returns void language plpgsql as $$ begin
  perform set_config('request.jwt.claims', json_build_object('email', e)::text, false);
  perform set_config('request.headers', case when f is null then '{}' else json_build_object('x-familia', f)::text end, false); end $$;
create or replace function pg_temp.confere(ok boolean, rotulo text) returns text language plpgsql as $$ begin
  if ok is not true then raise exception 'FALHOU: %', rotulo; end if; return 'ok: ' || rotulo; end $$;
create or replace function pg_temp.bloqueia(sql text, rotulo text) returns text language plpgsql as $$ begin
  begin execute sql; exception when insufficient_privilege or not_null_violation then return 'ok bloqueado: ' || rotulo; end;
  raise exception 'FALHOU (deveria bloquear): %', rotulo; end $$;
create or replace function pg_temp.linhas(sql text) returns int language plpgsql as $$ declare n int; begin execute sql; get diagnostics n = row_count; return n; end $$;

insert into compras_familias (nome) values ('Teste A'), ('Teste B'), ('Teste C');
select id as a from compras_familias where nome = 'Teste A' \gset
select id as b from compras_familias where nome = 'Teste B' \gset
select id as c from compras_familias where nome = 'Teste C' \gset
-- Ana: admin em A, comum em B. Bia: admin em B. Caio: só em C.
insert into compras_usuarios (email, familia_id, admin, criado_em) values
  ('ana@t.com', :a, true, now() - interval '2 days'), ('ana@t.com', :b, false, now() - interval '1 day'),
  ('bia@t.com', :b, true, now()), ('caio@t.com', :c, true, now());
set role authenticated;

select pg_temp.usa('ana@t.com');
select pg_temp.confere(compras_familia() = :a, 'sem cabeçalho usa a primeira família em que entrou');
select pg_temp.confere((select count(*) from compras_familias) = 2, 'vê o nome das duas famílias dela, e só delas');
select pg_temp.confere((select count(*) from compras_usuarios where email = 'ana@t.com') = 2, 'vê os dois cadastros dela');
select pg_temp.confere(not exists (select 1 from compras_usuarios where email = 'bia@t.com'), 'usando A, não vê as pessoas de B');

select pg_temp.usa('ana@t.com', :'a');
insert into compras_mercados (nome) values ('Mercado A');
insert into compras_itens (nome, categoria_id) select 'Item de A', min(id) from compras_categorias;
insert into compras_lista (item_id) select id from compras_itens where nome = 'Item de A';
insert into compras_compras (data, mercado) values (current_date, 'Mercado A');

select pg_temp.usa('ana@t.com', :'b');
select pg_temp.confere(compras_familia() = :b, 'com o cabeçalho usa a família escolhida');
select pg_temp.confere((select count(*) from compras_lista) + (select count(*) from compras_compras) + (select count(*) from compras_mercados)
  + (select count(*) from compras_itens where not padrao) = 0, 'usando B, não aparece nada de A');
insert into compras_mercados (nome) values ('Mercado B');
select pg_temp.confere((select familia_id from compras_mercados) = :b, 'o que ela cria usando B fica em B');
select pg_temp.confere(not compras_admin(), 'admin em A não é admin em B');
select pg_temp.bloqueia($$insert into compras_usuarios (email) values ('x@t.com')$$, 'usando B, incluir pessoa em B');
select pg_temp.bloqueia(format('insert into compras_usuarios (email, familia_id) values (''x@t.com'', %s)', :a), 'usando B, incluir pessoa em A');
select pg_temp.bloqueia(format('insert into compras_mercados (nome, familia_id) values (''x'', %s)', :a), 'usando B, gravar em A');
select pg_temp.confere(pg_temp.linhas($$update compras_usuarios set admin = true$$) = 0, 'não se promove a admin em B');

-- Família de que não participa, ou cabeçalho inválido: nenhum dado, em vez de cair em outra família
select pg_temp.usa('ana@t.com', :'c');
select pg_temp.confere(compras_familia() is null, 'família de que não participa não vale');
select pg_temp.confere((select count(*) from compras_lista) + (select count(*) from compras_mercados) = 0, 'e não mostra dado nenhum');
select pg_temp.bloqueia($$insert into compras_mercados (nome) values ('x')$$, 'gravar na família de que não participa');
select pg_temp.usa('ana@t.com', '1 or 1=1');
select pg_temp.confere(compras_familia() is null, 'cabeçalho inválido não vale');

-- Admin de B inclui quem já usa o app em C, e remove só de B
select pg_temp.usa('bia@t.com', :'b');
insert into compras_usuarios (email, familia_id) values ('caio@t.com', :b) on conflict (email, familia_id) do nothing;
select pg_temp.confere(not exists (select 1 from compras_usuarios where familia_id = :c), 'Bia não vê o cadastro de Caio em C');
select pg_temp.confere(pg_temp.linhas($$delete from compras_usuarios where email = 'caio@t.com'$$) = 1, 'remover Caio tira só de B');
select pg_temp.usa('caio@t.com', :'c');
select pg_temp.confere(compras_familia() = :c and compras_admin(), 'Caio continua admin em C');

-- Dono do app participando de outra família
select pg_temp.usa('luciano_kumagai@hotmail.com');
insert into compras_usuarios (email, familia_id, admin) values ('luciano_kumagai@hotmail.com', :b, true);
select pg_temp.usa('luciano_kumagai@hotmail.com', :'b');
select pg_temp.confere(compras_superadmin() and compras_familia() = :b, 'continua dono do app usando B');
select pg_temp.confere((select count(*) from compras_lista where familia_id = :a) = 0, 'não vê a lista de A');
select pg_temp.confere(pg_temp.linhas($$delete from compras_familias where id = (select familia_id from compras_usuarios where superadmin)$$) = 0, 'não apaga a família que guarda o cadastro de dono');
select pg_temp.confere(pg_temp.linhas($$delete from compras_usuarios where superadmin$$) = 0, 'não apaga o próprio cadastro de dono');
select pg_temp.confere(pg_temp.linhas(format('delete from compras_familias where id = %s', :b)) = 0, 'não apaga a família em uso');
select pg_temp.confere(pg_temp.linhas(format('delete from compras_familias where id = %s', :a)) = 1, 'apaga outra família');
reset role;
select pg_temp.confere(exists (select 1 from compras_usuarios where email = 'ana@t.com' and familia_id = :b), 'Ana continua em B depois de A ser apagada');
