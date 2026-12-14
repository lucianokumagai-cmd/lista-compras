-- Migração: listas de compras para datas especiais (Natal, Páscoa, Aniversário, Confraternização...).
-- Rode uma vez em um banco que já tem o esquema com famílias (schema.sql ou migracao_familias.sql).
-- É só acréscimo: a lista do dia a dia continua como está (ocasiao_id nulo) e o app antigo segue funcionando.

begin;

-- 1) Cada data especial da família: tipo da ocasião, nome e data prevista do evento
create table public.compras_ocasioes (
  id bigserial primary key,
  familia_id bigint not null references public.compras_familias(id) on delete cascade default public.compras_familia(),
  tipo text not null check (tipo in ('natal','ano_novo','pascoa','aniversario','confraternizacao','dia_das_maes','dia_dos_pais','festa_junina','churrasco','outro')),
  nome text not null check (length(trim(nome)) between 1 and 80),
  data_evento date not null,
  criado_por text not null default lower(auth.jwt()->>'email'),
  criado_em timestamptz not null default now(),
  constraint compras_ocasioes_id_familia_key unique (id, familia_id)
);
create index compras_ocasioes_familia_idx on public.compras_ocasioes (familia_id, data_evento);
create index compras_ocasioes_data_idx on public.compras_ocasioes (data_evento);

alter table public.compras_ocasioes enable row level security;
create policy compras_ocasioes_all on public.compras_ocasioes for all to authenticated
  using (familia_id = (select public.compras_familia()))
  with check (familia_id = (select public.compras_familia()));

-- 2) Lista: ocasiao_id nulo = lista do dia a dia; preenchido = lista daquela data especial.
--    A FK (ocasiao_id, familia_id) garante que a ocasião é da mesma família. Apagar a ocasião apaga a lista dela.
alter table public.compras_lista
  add column ocasiao_id bigint,
  add constraint compras_lista_ocasiao_fk foreign key (ocasiao_id, familia_id)
    references public.compras_ocasioes(id, familia_id) on delete cascade;
alter table public.compras_lista drop constraint compras_lista_familia_item_key;
alter table public.compras_lista add constraint compras_lista_familia_item_key
  unique nulls not distinct (familia_id, ocasiao_id, item_id);
create index compras_lista_ocasiao_idx on public.compras_lista (ocasiao_id);

-- 3) Compra: de qual lista ela foi feita. O nome da ocasião fica guardado para o histórico,
--    mesmo que a ocasião seja apagada depois (aí só ocasiao_id vira nulo).
alter table public.compras_compras
  add column ocasiao_id bigint,
  add column ocasiao text,
  add constraint compras_compras_ocasiao_fk foreign key (ocasiao_id, familia_id)
    references public.compras_ocasioes(id, familia_id) on delete set null (ocasiao_id);
create index compras_compras_ocasiao_idx on public.compras_compras (ocasiao_id);

-- 4) Limpeza automática: além das compras com mais de 12 meses,
--    apaga as datas especiais cujo evento foi há mais de 12 meses (e a lista delas).
create or replace function public.compras_limpar_antigas()
returns void language sql security definer set search_path = public as $$
  delete from public.compras_compras where data < (current_date - interval '12 months');
  delete from public.compras_ocasioes where data_evento < (current_date - interval '12 months');
$$;
revoke execute on function public.compras_limpar_antigas() from public, anon, authenticated;

commit;
