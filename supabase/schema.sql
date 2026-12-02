-- App Lista de Compras de Mercado: esquema (tabelas com prefixo compras_)

create table if not exists public.compras_usuarios (
  email text primary key check (email = lower(email)),
  nome text,
  admin boolean not null default false,
  criado_em timestamptz not null default now()
);

create or replace function public.compras_autorizado()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.compras_usuarios
                 where email = lower(coalesce(auth.jwt()->>'email','')));
$$;

create or replace function public.compras_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.compras_usuarios
                 where email = lower(coalesce(auth.jwt()->>'email','')) and admin);
$$;

create table if not exists public.compras_categorias (
  id serial primary key,
  nome text not null unique,
  ordem int not null default 100
);

create table if not exists public.compras_itens (
  id bigserial primary key,
  nome text not null,
  categoria_id int not null references public.compras_categorias(id),
  padrao boolean not null default false,
  criado_por text default lower(auth.jwt()->>'email'),
  criado_em timestamptz not null default now()
);
create unique index if not exists compras_itens_nome_uk on public.compras_itens (lower(nome));

create table if not exists public.compras_mercados (
  id bigserial primary key,
  nome text not null,
  criado_em timestamptz not null default now()
);
create unique index if not exists compras_mercados_nome_uk on public.compras_mercados (lower(nome));

-- Lista compartilhada do que precisa ser comprado
create table if not exists public.compras_lista (
  id bigserial primary key,
  item_id bigint not null unique references public.compras_itens(id) on delete cascade,
  quantidade text,
  adicionado_por text default lower(auth.jwt()->>'email'),
  adicionado_em timestamptz not null default now()
);

-- Cada ida ao mercado
create table if not exists public.compras_compras (
  id bigserial primary key,
  data date not null,
  mercado text not null,
  status text not null default 'em_andamento' check (status in ('em_andamento','finalizada')),
  iniciado_por text not null default lower(auth.jwt()->>'email'),
  criado_em timestamptz not null default now(),
  finalizada_em timestamptz
);
create index if not exists compras_compras_data_idx on public.compras_compras (data);

-- Itens de cada compra (comprado = foi para o carrinho; false = não encontrado/não comprado)
create table if not exists public.compras_compra_itens (
  id bigserial primary key,
  compra_id bigint not null references public.compras_compras(id) on delete cascade,
  item_id bigint references public.compras_itens(id) on delete set null,
  nome_item text not null,
  categoria text,
  quantidade text,
  comprado boolean not null default true,
  marcado_por text default lower(auth.jwt()->>'email'),
  marcado_em timestamptz not null default now(),
  unique (compra_id, item_id)
);

-- RLS: só e-mails cadastrados em compras_usuarios acessam
alter table public.compras_usuarios enable row level security;
alter table public.compras_categorias enable row level security;
alter table public.compras_itens enable row level security;
alter table public.compras_mercados enable row level security;
alter table public.compras_lista enable row level security;
alter table public.compras_compras enable row level security;
alter table public.compras_compra_itens enable row level security;

create policy compras_usuarios_sel on public.compras_usuarios for select to authenticated using (public.compras_autorizado());
create policy compras_usuarios_ins on public.compras_usuarios for insert to authenticated with check (public.compras_admin());
create policy compras_usuarios_upd on public.compras_usuarios for update to authenticated using (public.compras_admin()) with check (public.compras_admin());
create policy compras_usuarios_del on public.compras_usuarios for delete to authenticated using (public.compras_admin());

create policy compras_categorias_sel on public.compras_categorias for select to authenticated using (public.compras_autorizado());

create policy compras_itens_all on public.compras_itens for all to authenticated using (public.compras_autorizado()) with check (public.compras_autorizado());
create policy compras_mercados_all on public.compras_mercados for all to authenticated using (public.compras_autorizado()) with check (public.compras_autorizado());
create policy compras_lista_all on public.compras_lista for all to authenticated using (public.compras_autorizado()) with check (public.compras_autorizado());
create policy compras_compras_all on public.compras_compras for all to authenticated using (public.compras_autorizado()) with check (public.compras_autorizado());
create policy compras_compra_itens_all on public.compras_compra_itens for all to authenticated using (public.compras_autorizado()) with check (public.compras_autorizado());

revoke execute on function public.compras_autorizado() from public, anon;
revoke execute on function public.compras_admin() from public, anon;
grant execute on function public.compras_autorizado() to authenticated;
grant execute on function public.compras_admin() to authenticated;

-- Limpeza automática: apaga compras com mais de 12 meses
create or replace function public.compras_limpar_antigas()
returns void language sql security definer set search_path = public as $$
  delete from public.compras_compras where data < (current_date - interval '12 months');
$$;
revoke execute on function public.compras_limpar_antigas() from public, anon, authenticated;

-- Agenda a limpeza todo dia às 06:15 UTC (03:15 em Brasília)
create extension if not exists pg_cron;
select cron.schedule('compras-limpar-antigas', '15 6 * * *', 'select public.compras_limpar_antigas()');
