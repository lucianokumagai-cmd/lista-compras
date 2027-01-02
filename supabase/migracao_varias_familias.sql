-- Migração: a mesma pessoa (e-mail) pode participar de várias famílias e escolhe no app qual está usando.
-- Rode uma vez, depois de migracao_familias.sql e migracao_datas_especiais.sql, e ANTES de publicar o app novo.
-- Não altera nem apaga dados: cada pessoa continua na família em que já está, com o mesmo papel.
-- O app antigo continua funcionando, exceto incluir pessoas na aba Família, que passa a exigir o app novo.

begin;

-- 1) Uma linha por pessoa em cada família (antes, uma por pessoa)
alter table public.compras_usuarios drop constraint compras_usuarios_pkey;
alter table public.compras_usuarios add constraint compras_usuarios_pkey primary key (email, familia_id);

-- 2) Funções usadas nas políticas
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

revoke execute on function public.compras_minhas_familias() from public, anon;
grant execute on function public.compras_minhas_familias() to authenticated;

-- 3) Políticas que mudam (as demais já usam compras_familia() e passam a valer para a família em uso)
drop policy compras_familias_sel on public.compras_familias;
drop policy compras_familias_del on public.compras_familias;
drop policy compras_usuarios_sel on public.compras_usuarios;
drop policy compras_usuarios_del on public.compras_usuarios;

create policy compras_familias_sel on public.compras_familias for select to authenticated
  using (id in (select public.compras_minhas_familias()) or (select public.compras_superadmin()));

-- Não apaga a família em uso nem a que guarda o cadastro do dono do app
create policy compras_familias_del on public.compras_familias for delete to authenticated
  using ((select public.compras_superadmin()) and id is distinct from (select public.compras_familia())
         and not exists (select 1 from public.compras_usuarios u where u.familia_id = compras_familias.id and u.superadmin));

-- Vê as pessoas da família em uso e os próprios cadastros (para saber de quais famílias participa)
create policy compras_usuarios_sel on public.compras_usuarios for select to authenticated
  using (familia_id = (select public.compras_familia())
         or email = (select lower(coalesce(auth.jwt()->>'email','')))
         or (select public.compras_superadmin()));

create policy compras_usuarios_del on public.compras_usuarios for delete to authenticated
  using (((familia_id = (select public.compras_familia()) and (select public.compras_admin())) or (select public.compras_superadmin()))
         and not superadmin);

commit;
