-- Teste de isolamento entre famílias (rodar num Postgres de teste, NUNCA no banco de produção).
-- Preparação: banco com supabase/schema.sql + supabase/seed.sql, um stub de auth.jwt() que lê
-- current_setting('request.jwt.claims'), papel "authenticated" com grants nas tabelas, e dados da
-- família 1: um item próprio 'Item Custom Antigo' e uma compra.
-- Cada linha "ok bloqueado" é uma tentativa de acessar dados de outra família que o banco recusou.
\set QUIET on
create or replace function pg_temp.como(e text) returns void language plpgsql as $$ begin perform set_config('request.jwt.claims', json_build_object('email',e)::text, false); end $$;
create or replace function pg_temp.deve_falhar(sql text, rotulo text) returns text language plpgsql as $$
begin execute sql; return 'FALHOU (deveria bloquear): ' || rotulo;
exception when others then return 'ok bloqueado: ' || rotulo || ' -> ' || sqlerrm; end $$;
create or replace function pg_temp.linhas(sql text) returns int language plpgsql as $$ declare n int; begin execute sql; get diagnostics n = row_count; return n; end $$;
set role authenticated;

-- 1) Luciano (superadmin) cria a família Silva e o admin dela
select pg_temp.como('luciano_kumagai@hotmail.com');
insert into compras_familias (nome) values ('Família Silva');
insert into compras_usuarios (email, nome, admin, familia_id) select 'ana@x.com','Ana',true,id from compras_familias where nome='Família Silva';

-- 2) Ana usa o app
select pg_temp.como('ana@x.com');
select 'ana familia' t, public.compras_familia();
insert into compras_usuarios (email) values ('beto@x.com');
insert into compras_itens (nome, categoria_id) values ('Item Custom Antigo', 1); -- mesmo nome que a outra família: permitido
insert into compras_mercados (nome) values ('Mercado Antigo');
insert into compras_lista (item_id) select id from compras_itens where nome='Alface';
insert into compras_compras (data, mercado) values (current_date, 'Mercado Ana');
insert into compras_compra_itens (compra_id, item_id, nome_item) select c.id, i.id, i.nome from compras_compras c, compras_itens i where i.nome='Alface';
select 'ana vê usuarios' t, string_agg(email, ',') from compras_usuarios;
select 'ana vê familias' t, string_agg(nome, ',') from compras_familias;
select 'ana vê itens custom' t, count(*) from compras_itens where not padrao;
select 'ana vê itens padrao' t, count(*) from compras_itens where padrao;
select 'ana vê mercados' t, string_agg(nome||'#'||familia_id, ',') from compras_mercados;
select 'ana vê lista' t, count(*) from compras_lista;
select 'ana vê compras' t, count(*) from compras_compras;
select 'ana vê compra_itens' t, count(*) from compras_compra_itens;
select pg_temp.deve_falhar($$insert into compras_lista (item_id, familia_id) values ((select id from compras_itens where nome='Tomate'), 1)$$, 'lista em outra família');
reset role; select id as kitem from compras_itens where nome='Item Custom Antigo' and familia_id=1 \gset
select id as kcompra from compras_compras where familia_id=1 \gset
set role authenticated;
select pg_temp.deve_falhar(format('insert into compras_lista (item_id) values (%s)', :kitem), 'lista com item custom de outra família');
select pg_temp.deve_falhar(format('insert into compras_compra_itens (compra_id, nome_item) values (%s, ''x'')', :kcompra), 'item na compra de outra família');
select pg_temp.deve_falhar(format('insert into compras_compra_itens (compra_id, nome_item, familia_id) values (%s, ''x'', 1)', :kcompra), 'item na compra de outra família forçando familia_id');
select pg_temp.deve_falhar($$insert into compras_usuarios (email, familia_id) values ('intruso@x.com', 1)$$, 'usuário em outra família');
select pg_temp.deve_falhar($$insert into compras_usuarios (email, superadmin) values ('s@x.com', true)$$, 'criar superadmin');
select pg_temp.deve_falhar($$update compras_usuarios set superadmin = true where email='ana@x.com'$$, 'virar superadmin');
select pg_temp.deve_falhar($$update compras_usuarios set familia_id = 1 where email='beto@x.com'$$, 'mover usuário p/ outra família');
select pg_temp.deve_falhar($$insert into compras_familias (nome) values ('Nova')$$, 'admin de família cria família');
select pg_temp.deve_falhar($$insert into compras_mercados (nome, familia_id) values ('M', 1)$$, 'mercado em outra família');
select pg_temp.deve_falhar($$update compras_compras set familia_id = 1$$, 'mover compra p/ outra família');
select 'ana altera item padrão (linhas)' t, pg_temp.linhas($$update compras_itens set nome='Alface X' where nome='Alface'$$);
select 'ana apaga compras dos outros (linhas)' t, pg_temp.linhas(format('delete from compras_compras where id=%s', :kcompra));
select 'ana apaga usuarios dos outros (linhas)' t, pg_temp.linhas($$delete from compras_usuarios where email like '%kumagai%'$$);
select 'ana apaga familia (linhas)' t, pg_temp.linhas($$delete from compras_familias$$);

-- 3) Luiz (Kumagai, não admin)
select pg_temp.como('luizkumagai@hotmail.com');
select 'luiz vê usuarios' t, string_agg(email, ',') from compras_usuarios;
select 'luiz vê lista' t, count(*) from compras_lista;
select 'luiz vê compras' t, count(*) from compras_compras;
select 'luiz vê mercados' t, count(*) from compras_mercados;
select 'luiz vê itens custom' t, count(*) from compras_itens where not padrao;
select pg_temp.deve_falhar($$insert into compras_usuarios (email) values ('z@x.com')$$, 'não-admin adiciona usuário');

-- 4) Luciano (superadmin) vê todas as famílias e usuários, mas não as listas dos outros
select pg_temp.como('luciano_kumagai@hotmail.com');
select 'luciano vê familias' t, count(*) from compras_familias;
select 'luciano vê usuarios' t, count(*) from compras_usuarios;
select 'luciano vê lista' t, count(*) from compras_lista;
select 'luciano vê compras' t, count(*) from compras_compras;
select 'luciano vê itens custom' t, count(*) from compras_itens where not padrao;
select 'luciano edita item padrão (linhas)' t, pg_temp.linhas($$update compras_itens set nome='Alface' where nome='Alface'$$);

-- 5) e-mail não autorizado
select pg_temp.como('estranho@x.com');
select 'estranho vê itens' t, count(*) from compras_itens;
select 'estranho vê usuarios' t, count(*) from compras_usuarios;
select pg_temp.deve_falhar($$insert into compras_lista (item_id) values (1)$$, 'estranho insere');

-- 6) retenção continua global
reset role;
insert into compras_compras (data, mercado, familia_id, status) values (current_date - 400, 'velho', 2, 'finalizada');
select public.compras_limpar_antigas();
select 'compras antigas restantes' t, count(*) from compras_compras where data < current_date - 365;
-- apagar família apaga tudo dela
select pg_temp.como('luciano_kumagai@hotmail.com'); set role authenticated;
select 'luciano apaga Silva (linhas)' t, pg_temp.linhas($$delete from compras_familias where nome='Família Silva'$$);
reset role;
select 'restou de Silva' t, (select count(*) from compras_usuarios where familia_id=2) + (select count(*) from compras_lista where familia_id=2) + (select count(*) from compras_compras where familia_id=2) + (select count(*) from compras_itens where familia_id=2);
