-- Migração: várias famílias no mesmo app, sem uma ver os dados da outra.
-- Rode uma vez em um banco que já tem o esquema antigo (supabase/schema.sql antes desta versão).
-- Todos os dados atuais passam para a primeira família, "Família Kumagai".
-- O app antigo continua funcionando depois desta migração (familia_id é preenchido sozinho).

begin;

-- 1) Famílias
create table public.compras_familias (
  id bigserial primary key,
  nome text not null,
  criado_em timestamptz not null default now()
);
create unique index compras_familias_nome_uk on public.compras_familias (lower(nome));
insert into public.compras_familias (nome) values ('Família Kumagai');

-- 2) Cada usuário pertence a uma família; "superadmin" é o dono do app (cria famílias)
alter table public.compras_usuarios
  add column familia_id bigint references public.compras_familias(id) on delete cascade,
  add column superadmin boolean not null default false;
update public.compras_usuarios set familia_id = (select min(id) from public.compras_familias);
update public.compras_usuarios set superadmin = true, admin = true where email = 'luciano_kumagai@hotmail.com';
alter table public.compras_usuarios alter column familia_id set not null;
create index compras_usuarios_familia_idx on public.compras_usuarios (familia_id);

-- 3) Funções usadas nas políticas (security definer: leem compras_usuarios sem passar pelo RLS)
create or replace function public.compras_familia()
returns bigint language sql stable security definer set search_path = public as $$
  select familia_id from public.compras_usuarios
  where email = lower(coalesce(auth.jwt()->>'email',''));
$$;

create or replace function public.compras_superadmin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.compras_usuarios
                 where email = lower(coalesce(auth.jwt()->>'email','')) and superadmin);
$$;

revoke execute on function public.compras_familia() from public, anon;
revoke execute on function public.compras_superadmin() from public, anon;
grant execute on function public.compras_familia() to authenticated;
grant execute on function public.compras_superadmin() to authenticated;

alter table public.compras_usuarios alter column familia_id set default public.compras_familia();

-- 4) Itens: os padrão (familia_id nulo) são de todos; os criados por uma família são só dela
alter table public.compras_itens add column familia_id bigint references public.compras_familias(id) on delete cascade;
update public.compras_itens set familia_id = (select min(id) from public.compras_familias) where not padrao;
alter table public.compras_itens alter column familia_id set default public.compras_familia();
alter table public.compras_itens add constraint compras_itens_padrao_ck check (padrao = (familia_id is null));
drop index if exists public.compras_itens_nome_uk;
create unique index compras_itens_nome_uk on public.compras_itens (coalesce(familia_id, 0), lower(nome));
create index compras_itens_familia_idx on public.compras_itens (familia_id);

-- 5) Mercados, lista, compras e itens de compra: sempre de uma família
alter table public.compras_mercados add column familia_id bigint references public.compras_familias(id) on delete cascade;
update public.compras_mercados set familia_id = (select min(id) from public.compras_familias);
alter table public.compras_mercados alter column familia_id set not null, alter column familia_id set default public.compras_familia();
drop index if exists public.compras_mercados_nome_uk;
create unique index compras_mercados_nome_uk on public.compras_mercados (familia_id, lower(nome));

alter table public.compras_lista add column familia_id bigint references public.compras_familias(id) on delete cascade;
update public.compras_lista set familia_id = (select min(id) from public.compras_familias);
alter table public.compras_lista alter column familia_id set not null, alter column familia_id set default public.compras_familia();
alter table public.compras_lista drop constraint if exists compras_lista_item_id_key;
alter table public.compras_lista add constraint compras_lista_familia_item_key unique (familia_id, item_id);

alter table public.compras_compras add column familia_id bigint references public.compras_familias(id) on delete cascade;
update public.compras_compras set familia_id = (select min(id) from public.compras_familias);
alter table public.compras_compras alter column familia_id set not null, alter column familia_id set default public.compras_familia();
alter table public.compras_compras add constraint compras_compras_id_familia_key unique (id, familia_id);
create index compras_compras_familia_idx on public.compras_compras (familia_id, data);

alter table public.compras_compra_itens add column familia_id bigint;
update public.compras_compra_itens ci set familia_id = c.familia_id from public.compras_compras c where c.id = ci.compra_id;
alter table public.compras_compra_itens alter column familia_id set not null, alter column familia_id set default public.compras_familia();
-- O item de compra precisa ser da mesma família da compra (garantido pelo banco)
alter table public.compras_compra_itens add constraint compras_compra_itens_compra_familia_fk
  foreign key (compra_id, familia_id) references public.compras_compras(id, familia_id) on delete cascade;

-- 6) Políticas RLS: cada família só enxerga e altera o que é dela
drop policy if exists compras_usuarios_sel on public.compras_usuarios;
drop policy if exists compras_usuarios_ins on public.compras_usuarios;
drop policy if exists compras_usuarios_upd on public.compras_usuarios;
drop policy if exists compras_usuarios_del on public.compras_usuarios;
drop policy if exists compras_itens_all on public.compras_itens;
drop policy if exists compras_mercados_all on public.compras_mercados;
drop policy if exists compras_lista_all on public.compras_lista;
drop policy if exists compras_compras_all on public.compras_compras;
drop policy if exists compras_compra_itens_all on public.compras_compra_itens;

alter table public.compras_familias enable row level security;
create policy compras_familias_sel on public.compras_familias for select to authenticated
  using (id = (select public.compras_familia()) or (select public.compras_superadmin()));
create policy compras_familias_ins on public.compras_familias for insert to authenticated
  with check ((select public.compras_superadmin()));
create policy compras_familias_upd on public.compras_familias for update to authenticated
  using ((id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
  with check ((id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()));
create policy compras_familias_del on public.compras_familias for delete to authenticated
  using ((select public.compras_superadmin()) and id <> (select public.compras_familia()));

create policy compras_usuarios_sel on public.compras_usuarios for select to authenticated
  using (familia_id = (select public.compras_familia()) or (select public.compras_superadmin()));
create policy compras_usuarios_ins on public.compras_usuarios for insert to authenticated
  with check (((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
              and (not superadmin or (select public.compras_superadmin())));
create policy compras_usuarios_upd on public.compras_usuarios for update to authenticated
  using ((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
  with check (((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
              and (not superadmin or (select public.compras_superadmin())));
create policy compras_usuarios_del on public.compras_usuarios for delete to authenticated
  using ((familia_id = (select public.compras_familia()) and (select public.compras_admin()) and not superadmin) or (select public.compras_superadmin()));

-- Itens: vê os padrão + os da família; altera só os da família (padrão, só o superadmin)
create policy compras_itens_sel on public.compras_itens for select to authenticated
  using ((select public.compras_autorizado()) and (familia_id is null or familia_id = (select public.compras_familia())));
create policy compras_itens_ins on public.compras_itens for insert to authenticated
  with check (familia_id = (select public.compras_familia()) or (familia_id is null and (select public.compras_superadmin())));
create policy compras_itens_upd on public.compras_itens for update to authenticated
  using (familia_id = (select public.compras_familia()) or (familia_id is null and (select public.compras_superadmin())))
  with check (familia_id = (select public.compras_familia()) or (familia_id is null and (select public.compras_superadmin())));
create policy compras_itens_del on public.compras_itens for delete to authenticated
  using (familia_id = (select public.compras_familia()) or (familia_id is null and (select public.compras_superadmin())));

create policy compras_mercados_all on public.compras_mercados for all to authenticated
  using (familia_id = (select public.compras_familia()))
  with check (familia_id = (select public.compras_familia()));

-- Lista: só itens que a família enxerga (padrão ou dela)
create policy compras_lista_all on public.compras_lista for all to authenticated
  using (familia_id = (select public.compras_familia()))
  with check (familia_id = (select public.compras_familia())
              and exists (select 1 from public.compras_itens i where i.id = item_id));

create policy compras_compras_all on public.compras_compras for all to authenticated
  using (familia_id = (select public.compras_familia()))
  with check (familia_id = (select public.compras_familia()));

create policy compras_compra_itens_all on public.compras_compra_itens for all to authenticated
  using (familia_id = (select public.compras_familia()))
  with check (familia_id = (select public.compras_familia())
              and (item_id is null or exists (select 1 from public.compras_itens i where i.id = item_id)));

grant select, insert, update, delete on public.compras_familias to authenticated;
grant usage, select on sequence public.compras_familias_id_seq to authenticated;

commit;
