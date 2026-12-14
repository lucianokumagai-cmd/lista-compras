-- Teste das listas para datas especiais (rodar num Postgres de teste, NUNCA no banco de produção).
-- Preparação igual à de isolamento_familias.sql, com supabase/migracao_datas_especiais.sql aplicada.
\set QUIET on
create or replace function pg_temp.como(e text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claims', json_build_object('email',e)::text, false); end $$;
create or replace function pg_temp.deve_falhar(sql text, rotulo text) returns text language plpgsql as $$
begin execute sql; return 'FALHOU (deveria bloquear): ' || rotulo;
exception when others then return 'ok bloqueado: ' || rotulo || ' -> ' || sqlerrm; end $$;

-- Família 1 cria uma ocasião e põe itens na lista dela e na lista do dia a dia
select pg_temp.como('luciano_kumagai@hotmail.com');
set role authenticated;
insert into compras_ocasioes (tipo, nome, data_evento) values ('natal', 'Natal', '2026-12-25');
insert into compras_lista (item_id) select id from compras_itens where nome = 'Alface';
insert into compras_lista (item_id, ocasiao_id) select i.id, o.id from compras_itens i, compras_ocasioes o where i.nome = 'Alface';
select 'mesmo item nas duas listas' t, count(*) from compras_lista where item_id = (select id from compras_itens where nome = 'Alface');
select pg_temp.deve_falhar($$insert into compras_lista (item_id) select id from compras_itens where nome = 'Alface'$$, 'item repetido na lista do dia a dia');
select pg_temp.deve_falhar($$insert into compras_lista (item_id, ocasiao_id) select i.id, o.id from compras_itens i, compras_ocasioes o where i.nome = 'Alface'$$, 'item repetido na lista da ocasião');
select pg_temp.deve_falhar($$insert into compras_ocasioes (tipo, nome, data_evento) values ('xyz', 'X', current_date)$$, 'tipo inválido');
insert into compras_compras (data, mercado, ocasiao_id, ocasiao) select current_date, 'Mercado', id, nome from compras_ocasioes;
reset role;

-- Família 2 não vê nem usa a ocasião da família 1
insert into compras_familias (nome) values ('Família Teste');
insert into compras_usuarios (email, familia_id) select 'outra@x.com', id from compras_familias where nome = 'Família Teste';
select pg_temp.como('outra@x.com');
set role authenticated;
select 'família 2 vê ocasiões' t, count(*) from compras_ocasioes;
reset role;
select pg_temp.como('outra@x.com');
select pg_temp.deve_falhar(format('set local role authenticated; insert into compras_lista (item_id, ocasiao_id) values (%s, %s)',
  (select id from compras_itens where nome = 'Alface'), (select min(id) from compras_ocasioes)), 'lista ligada à ocasião de outra família');
create or replace function pg_temp.alterou(sql text) returns int language plpgsql as $$ declare n int; begin execute 'set local role authenticated'; execute sql; get diagnostics n = row_count; execute 'reset role'; return n; end $$;
select 'família 2 alterou/apagou ocasião da família 1 (deve ser 0)' t,
  pg_temp.alterou($$update compras_ocasioes set nome = 'hack'$$) + pg_temp.alterou($$delete from compras_ocasioes$$) n;

-- Apagar a ocasião apaga a lista dela, mas a compra fica no histórico com o nome
delete from compras_ocasioes;
select 'lista restante (só dia a dia)' t, count(*), bool_and(ocasiao_id is null) from compras_lista;
select 'compra mantida' t, count(*), max(ocasiao), bool_and(ocasiao_id is null), max(familia_id) from compras_compras;

-- Limpeza: ocasião com evento há mais de 12 meses some; recente fica
insert into compras_ocasioes (familia_id, tipo, nome, data_evento, criado_por) values (1, 'pascoa', 'Velha', current_date - 400, 'x'), (1, 'natal', 'Recente', current_date - 300, 'x');
select public.compras_limpar_antigas();
select 'ocasiões após limpeza' t, string_agg(nome, ',') from compras_ocasioes;
