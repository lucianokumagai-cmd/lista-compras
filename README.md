# Lista de Compras de Mercado

App web (uma página, `index.html`) para a lista de compras compartilhada da família. Várias famílias podem usar o mesmo app: cada uma só vê a própria lista, compras, histórico, mercados e itens cadastrados.

- Lista alimentada por todos os usuários autorizados, com catálogo padrão por categoria e opção de criar itens.
- **Iniciar compra** habilita data e mercado; depois a lista aparece com caixas para marcar o que foi para o carrinho.
- Itens fora da lista podem ser incluídos durante a compra; itens não comprados continuam na lista e podem ser registrados no histórico.
- **Listas para datas especiais** (Natal, Ano Novo, Páscoa, Aniversário, Confraternização, Dia das Mães, Dia dos Pais, Festa Junina, Churrasco ou outra ocasião): na aba Lista, **+ Data especial** cria uma lista separada com o nome e a data prevista do evento. Ao iniciar a compra, escolhe-se qual lista usar; a compra aparece no histórico com o nome da ocasião. A lista da ocasião é apagada sozinha 12 meses depois do evento.
- Histórico dos últimos 12 meses; compras mais antigas são apagadas todo dia às 03:15 (horário de Brasília) por `pg_cron`.
- Acesso restrito aos e-mails da tabela `compras_usuarios`, cada um ligado a uma ou mais famílias (`compras_familias`), com uma linha e um papel por família. Quem participa de mais de uma escolhe no topo do app qual está usando; a escolha fica guardada no aparelho e vai em cada pedido no cabeçalho `x-familia`, que o banco confere (`compras_familia()`). O isolamento é garantido no banco por RLS com `familia_id`, não só na tela.
- Papéis: **dono do app** (`superadmin`) cria famílias e cadastra o administrador de cada uma, sem ver as listas daquelas de que não participa; **admin** da família adiciona e remove pessoas da própria família (aba Família).
- O catálogo padrão é comum a todas as famílias (só o dono do app altera); itens criados por uma família ficam só nela.

Backend: Supabase (projeto "Lista de Compras", sa-east-1). Esquema em `supabase/` (`schema.sql` para banco novo; `migracao_familias.sql`, `migracao_datas_especiais.sql` e `migracao_varias_familias.sql`, nessa ordem, para atualizar um banco de versões anteriores; `testes/` tem os testes de isolamento, datas especiais e pessoa em várias famílias).

## Instalar como app (PWA)

O app pode ser instalado na tela inicial do celular e abre em tela cheia, como um app comum. As instruções também aparecem na aba **Conta** (somem quando o app já está instalado).

- **Android (Chrome):** aba Conta → **Instalar app**, ou menu ⋮ → **Adicionar à tela inicial / Instalar app**.
- **iPhone/iPad (Safari):** Compartilhar → **Adicionar à Tela de Início** → deixe **Abrir como App da Web** ligado → **Adicionar**. No app instalado é preciso entrar com e-mail e senha uma vez (o iOS separa o app do Safari).

Arquivos: `manifest.webmanifest` (nome, cores e ícones), `icons/` (ícones, incluindo `apple-touch-icon.png` para o iOS) e `sw.js` (service worker). A página sempre busca a versão nova na rede e só usa a cópia guardada quando está sem internet; sem conexão o app abre e mostra o aviso "Sem internet" em vez de deslogar. Os dados (lista, compras) continuam só no Supabase.
