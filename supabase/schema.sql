-- App Lista de Compras de Mercado: esquema (tabelas com prefixo compras_)
-- Várias famílias usam o mesmo banco; cada uma só enxerga os próprios dados (RLS por familia_id).
-- Para atualizar um banco criado com uma versão anterior, rode as migrações em ordem:
-- supabase/migracao_familias.sql, supabase/migracao_datas_especiais.sql e supabase/migracao_varias_familias.sql.

create table if not exists public.compras_familias (
  id bigserial primary key,
  nome text not null,
  criado_em timestamptz not null default now()
);
create unique index if not exists compras_familias_nome_uk on public.compras_familias (lower(nome));

-- Uma linha por pessoa em cada família: o mesmo e-mail pode participar de várias, com papel próprio em cada uma
-- superadmin = dono do app (cria famílias); admin = gerencia os usuários da própria família
create table if not exists public.compras_usuarios (
  email text not null check (email = lower(email)),
  nome text,
  admin boolean not null default false,
  superadmin boolean not null default false,
  familia_id bigint not null references public.compras_familias(id) on delete cascade,
  criado_em timestamptz not null default now(),
  primary key (email, familia_id)
);
create index if not exists compras_usuarios_familia_idx on public.compras_usuarios (familia_id);

create or replace function public.compras_autorizado()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.compras_usuarios
                 where email = lower(coalesce(auth.jwt()->>'email','')));
$$;

create or replace function public.compras_superadmin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.compras_usuarios
                 where email = lower(coalesce(auth.jwt()->>'email','')) and superadmin);
$$;

-- Famílias de que a pessoa participa (pode ser mais de uma)
create or replace function public.compras_minhas_familias()
returns setof bigint language sql stable security definer set search_path = public as $$
  select familia_id from public.compras_usuarios
  where email = lower(coalesce(auth.jwt()->>'email',''));
$$;

-- Família em uso neste pedido: o app manda o cabeçalho x-familia com a família escolhida no aparelho.
-- Só vale se a pessoa participa dela; senão devolve nulo (nenhum dado), nunca cai em outra família.
-- Sem o cabeçalho, usa a família em que a pessoa entrou primeiro.
create or replace function public.compras_familia()
returns bigint language sql stable security definer set search_path = public as $$
  select u.familia_id
  from public.compras_usuarios u,
       (select nullif(nullif(current_setting('request.headers', true), '')::json->>'x-familia', '') as pedida) h
  where u.email = lower(coalesce(auth.jwt()->>'email',''))
    and (h.pedida is null or u.familia_id::text = h.pedida)
  order by u.criado_em, u.familia_id
  limit 1;
$$;

-- Admin da família em uso (ser admin em uma família não dá poder nas outras)
create or replace function public.compras_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.compras_usuarios
                 where email = lower(coalesce(auth.jwt()->>'email',''))
                   and familia_id = public.compras_familia() and admin);
$$;

alter table public.compras_usuarios alter column familia_id set default public.compras_familia();

create table if not exists public.compras_categorias (
  id serial primary key,
  nome text not null unique,
  ordem int not null default 100
);

-- Itens padrão (familia_id nulo) são de todas as famílias; os criados por uma família são só dela
create table if not exists public.compras_itens (
  id bigserial primary key,
  nome text not null,
  categoria_id int not null references public.compras_categorias(id),
  padrao boolean not null default false,
  familia_id bigint references public.compras_familias(id) on delete cascade default public.compras_familia(),
  criado_por text default lower(auth.jwt()->>'email'),
  criado_em timestamptz not null default now(),
  constraint compras_itens_padrao_ck check (padrao = (familia_id is null))
);
create unique index if not exists compras_itens_nome_uk on public.compras_itens (coalesce(familia_id, 0), lower(nome));
create index if not exists compras_itens_cat_idx on public.compras_itens (categoria_id);
create index if not exists compras_itens_familia_idx on public.compras_itens (familia_id);

create table if not exists public.compras_mercados (
  id bigserial primary key,
  nome text not null,
  familia_id bigint not null references public.compras_familias(id) on delete cascade default public.compras_familia(),
  criado_em timestamptz not null default now()
);
create unique index if not exists compras_mercados_nome_uk on public.compras_mercados (familia_id, lower(nome));

-- Datas especiais da família (Natal, Páscoa, Aniversário...), cada uma com a própria lista
create table if not exists public.compras_ocasioes (
  id bigserial primary key,
  familia_id bigint not null references public.compras_familias(id) on delete cascade default public.compras_familia(),
  tipo text not null check (tipo in ('natal','ano_novo','pascoa','aniversario','confraternizacao','dia_das_maes','dia_dos_pais','festa_junina','churrasco','outro')),
  nome text not null check (length(trim(nome)) between 1 and 80),
  data_evento date not null,
  criado_por text not null default lower(auth.jwt()->>'email'),
  criado_em timestamptz not null default now(),
  constraint compras_ocasioes_id_familia_key unique (id, familia_id)
);
create index if not exists compras_ocasioes_familia_idx on public.compras_ocasioes (familia_id, data_evento);
create index if not exists compras_ocasioes_data_idx on public.compras_ocasioes (data_evento);

-- Lista de cada família do que precisa ser comprado
-- ocasiao_id nulo = lista do dia a dia; preenchido = lista daquela data especial (apagada junto com ela)
create table if not exists public.compras_lista (
  id bigserial primary key,
  item_id bigint not null references public.compras_itens(id) on delete cascade,
  familia_id bigint not null references public.compras_familias(id) on delete cascade default public.compras_familia(),
  ocasiao_id bigint,
  quantidade text,
  adicionado_por text default lower(auth.jwt()->>'email'),
  adicionado_em timestamptz not null default now(),
  constraint compras_lista_familia_item_key unique nulls not distinct (familia_id, ocasiao_id, item_id),
  constraint compras_lista_ocasiao_fk foreign key (ocasiao_id, familia_id)
    references public.compras_ocasioes(id, familia_id) on delete cascade
);
create index if not exists compras_lista_ocasiao_idx on public.compras_lista (ocasiao_id);

-- Cada ida ao mercado
create table if not exists public.compras_compras (
  id bigserial primary key,
  familia_id bigint not null references public.compras_familias(id) on delete cascade default public.compras_familia(),
  data date not null,
  mercado text not null,
  status text not null default 'em_andamento' check (status in ('em_andamento','finalizada')),
  iniciado_por text not null default lower(auth.jwt()->>'email'),
  criado_em timestamptz not null default now(),
  finalizada_em timestamptz,
  ocasiao_id bigint,  -- compra feita para uma data especial (nulo = dia a dia)
  ocasiao text,       -- nome da data especial, guardado para o histórico
  constraint compras_compras_id_familia_key unique (id, familia_id),
  constraint compras_compras_ocasiao_fk foreign key (ocasiao_id, familia_id)
    references public.compras_ocasioes(id, familia_id) on delete set null (ocasiao_id)
);
create index if not exists compras_compras_ocasiao_idx on public.compras_compras (ocasiao_id);
create index if not exists compras_compras_data_idx on public.compras_compras (data);
create index if not exists compras_compras_familia_idx on public.compras_compras (familia_id, data);

-- Itens de cada compra (comprado = foi para o carrinho; false = não encontrado/não comprado)
-- A FK (compra_id, familia_id) garante que o item é da mesma família da compra
create table if not exists public.compras_compra_itens (
  id bigserial primary key,
  compra_id bigint not null references public.compras_compras(id) on delete cascade,
  familia_id bigint not null default public.compras_familia(),
  item_id bigint references public.compras_itens(id) on delete set null,
  nome_item text not null,
  categoria text,
  quantidade text,
  comprado boolean not null default true,
  marcado_por text default lower(auth.jwt()->>'email'),
  marcado_em timestamptz not null default now(),
  unique (compra_id, item_id),
  constraint compras_compra_itens_compra_familia_fk foreign key (compra_id, familia_id)
    references public.compras_compras(id, familia_id) on delete cascade
);
create index if not exists compras_compra_itens_item_idx on public.compras_compra_itens (item_id);

-- RLS: só e-mails cadastrados acessam, e cada família só vê o que é dela
alter table public.compras_familias enable row level security;
alter table public.compras_usuarios enable row level security;
alter table public.compras_categorias enable row level security;
alter table public.compras_itens enable row level security;
alter table public.compras_mercados enable row level security;
alter table public.compras_ocasioes enable row level security;
alter table public.compras_lista enable row level security;
alter table public.compras_compras enable row level security;
alter table public.compras_compra_itens enable row level security;

create policy compras_categorias_sel on public.compras_categorias for select to authenticated using ((select public.compras_autorizado()));
create policy compras_familias_sel on public.compras_familias for select to authenticated
  using (id in (select public.compras_minhas_familias()) or (select public.compras_superadmin()));
create policy compras_familias_ins on public.compras_familias for insert to authenticated
  with check ((select public.compras_superadmin()));
create policy compras_familias_upd on public.compras_familias for update to authenticated
  using ((id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
  with check ((id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()));
-- Não apaga a família em uso nem a que guarda o cadastro do dono do app
create policy compras_familias_del on public.compras_familias for delete to authenticated
  using ((select public.compras_superadmin()) and id is distinct from (select public.compras_familia())
         and not exists (select 1 from public.compras_usuarios u where u.familia_id = compras_familias.id and u.superadmin));

-- Vê as pessoas da família em uso e os próprios cadastros (para saber de quais famílias participa)
create policy compras_usuarios_sel on public.compras_usuarios for select to authenticated
  using (familia_id = (select public.compras_familia())
         or email = (select lower(coalesce(auth.jwt()->>'email','')))
         or (select public.compras_superadmin()));
create policy compras_usuarios_ins on public.compras_usuarios for insert to authenticated
  with check (((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
              and (not superadmin or (select public.compras_superadmin())));
create policy compras_usuarios_upd on public.compras_usuarios for update to authenticated
  using ((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
  with check (((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
              and (not superadmin or (select public.compras_superadmin())));
create policy compras_usuarios_del on public.compras_usuarios for delete to authenticated
  using (((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
         and not superadmin);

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

create policy compras_ocasioes_all on public.compras_ocasioes for all to authenticated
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

revoke execute on function public.compras_autorizado() from public, anon;
revoke execute on function public.compras_admin() from public, anon;
revoke execute on function public.compras_superadmin() from public, anon;
revoke execute on function public.compras_familia() from public, anon;
revoke execute on function public.compras_minhas_familias() from public, anon;
grant execute on function public.compras_autorizado() to authenticated;
grant execute on function public.compras_admin() to authenticated;
grant execute on function public.compras_superadmin() to authenticated;
grant execute on function public.compras_familia() to authenticated;
grant execute on function public.compras_minhas_familias() to authenticated;

-- Limpeza automática: apaga compras com mais de 12 meses e datas especiais cujo evento foi há mais de 12 meses
create or replace function public.compras_limpar_antigas()
returns void language sql security definer set search_path = public as $$
  delete from public.compras_compras where data < (current_date - interval '12 months');
  delete from public.compras_ocasioes where data_evento < (current_date - interval '12 months');
$$;
revoke execute on function public.compras_limpar_antigas() from public, anon, authenticated;

-- Agenda a limpeza todo dia às 06:15 UTC (03:15 em Brasília)
create extension if not exists pg_cron;
select cron.schedule('compras-limpar-antigas', '15 6 * * *', 'select public.compras_limpar_antigas()');
