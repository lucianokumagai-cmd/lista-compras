# Lista de Compras de Mercado

App web (uma página, `index.html`) para a lista de compras compartilhada da família. Várias famílias podem usar o mesmo app: cada uma só vê a própria lista, compras, histórico, mercados e itens cadastrados.

- Lista alimentada por todos os usuários autorizados, com catálogo padrão por categoria e opção de criar itens.
- **Iniciar compra** habilita data e mercado; depois a lista aparece com caixas para marcar o que foi para o carrinho.
- Itens fora da lista podem ser incluídos durante a compra; itens não comprados continuam na lista e podem ser registrados no histórico.
- Histórico dos últimos 12 meses; compras mais antigas são apagadas todo dia às 03:15 (horário de Brasília) por `pg_cron`.
- Acesso restrito aos e-mails da tabela `compras_usuarios`, cada um ligado a uma família (`compras_familias`). O isolamento é garantido no banco por RLS com `familia_id`, não só na tela.
- Papéis: **dono do app** (`superadmin`) cria famílias e cadastra o administrador de cada uma, sem ver as listas delas; **admin** da família adiciona e remove pessoas da própria família (aba Família).
- O catálogo padrão é comum a todas as famílias (só o dono do app altera); itens criados por uma família ficam só nela.

Backend: Supabase (projeto "Lista de Compras", sa-east-1). Esquema em `supabase/` (`schema.sql` para banco novo; `migracao_familias.sql` para atualizar um banco da versão anterior; `testes/isolamento_familias.sql` testa o isolamento).
