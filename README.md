# Lista de Compras de Mercado

App web (uma página, `index.html`) para a lista de compras compartilhada da família.

- Lista alimentada por todos os usuários autorizados, com catálogo padrão por categoria e opção de criar itens.
- **Iniciar compra** habilita data e mercado; depois a lista aparece com caixas para marcar o que foi para o carrinho.
- Itens fora da lista podem ser incluídos durante a compra; itens não comprados continuam na lista e podem ser registrados no histórico.
- Histórico dos últimos 12 meses; compras mais antigas são apagadas todo dia às 03:15 (horário de Brasília) por `pg_cron`.
- Acesso restrito aos e-mails da tabela `compras_usuarios` (administradores adicionam pela aba Usuários).

Backend: Supabase (projeto "Lista de Compras", sa-east-1). Esquema em `supabase/`.
