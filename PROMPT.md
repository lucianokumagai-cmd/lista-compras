# Prompt: implantar e evoluir o app Lista de Compras de Mercado

Copie tudo abaixo da linha e cole em um assistente de programação (por exemplo, Claude Code). Antes, troque os itens entre `<>` pelos seus dados.

---

Quero implantar, na minha própria conta, uma cópia do app **Lista de Compras de Mercado** e depois continuar desenvolvendo. O código de referência está no repositório público https://github.com/lucianokumagai-cmd/lista-compras (arquivos `index.html`, `supabase/schema.sql` e `supabase/seed.sql`). Use esse código como ponto de partida; não reescreva do zero.

## Meus dados

- Conta GitHub: `<meu-usuario-github>`
- Nome do repositório novo: `<lista-compras>`
- Região do Supabase: `sa-east-1` (São Paulo), salvo se eu disser outra
- E-mail do administrador: `<meu-email>`
- Outros e-mails autorizados: `<email1>, <email2>`

## O que o app faz (requisitos que devem ser mantidos)

1. **Interface em português do Brasil**, pensada para celular (uma coluna, botões grandes, barra de abas embaixo: Lista, Compra, Histórico, Família, Conta).
2. **Lista por família**: o app atende várias famílias, e cada uma só vê os próprios dados (lista, compras, histórico, mercados, itens criados), garantido por RLS com `familia_id`. Dentro da família, todos veem e alimentam a mesma lista do que precisa ser comprado, com quantidade opcional e quem adicionou. A lista se atualiza sozinha a cada 20 segundos.
3. **Catálogo padrão** com cerca de 150 itens em 12 categorias de supermercado (Hortifrúti, Padaria, Açougue e Peixaria, Frios e Laticínios, Mercearia, Bebidas, Congelados, Limpeza, Higiene e Beleza, Bebês, Pet, Utilidades do Lar). Busca por nome e botão **+ Outros** para cadastrar um item novo (nome, categoria, quantidade), que fica salvo no catálogo da família e já entra na lista. O catálogo padrão é comum a todas as famílias e só o dono do app (superadmin) altera.
4. **Iniciar compra**: um botão que só então habilita os campos **data** (padrão: hoje) e **mercado** (com sugestões dos mercados já usados). Depois de preenchidos, a lista aparece com caixas de marcar conforme cada produto vai para o carrinho, agrupada por categoria e com barra de progresso.
5. Durante a compra, dá para incluir **item fora da lista** (entra na lista e já fica marcado).
6. **Finalizar compra**: os itens marcados saem da lista e ficam no histórico; os **não comprados continuam na lista** para a próxima vez e, se a pessoa quiser, ficam registrados no histórico como "não comprados". Também existe "Cancelar compra".
7. **Histórico dos últimos 12 meses**: compras por data e mercado, itens de cada uma e ranking dos mais comprados.
8. **Limpeza automática**: compras com mais de 12 meses são apagadas todo dia por `pg_cron` (função `compras_limpar_antigas`).
9. **Usuários e famílias**: só e-mails da tabela `compras_usuarios` acessam os dados, e cada e-mail pode participar de uma ou mais famílias (`compras_familias`), com uma linha e um papel (admin ou não) em cada uma. Quem participa de mais de uma escolhe no topo do app qual está usando (cabeçalho `x-familia`, conferido no banco por `compras_familia()`). O dono do app (`superadmin`) cria famílias e cadastra o administrador de cada uma, sem ver as listas daquelas de que não participa. Administradores da família adicionam vários e-mails de uma vez e removem acessos pela aba Família.
10. **Login por e-mail e senha** com três abas: Entrar, Primeiro acesso (senha + repetir) e Esqueci a senha (envia link; ao voltar pelo link o app abre a tela "Criar nova senha"). A aba Conta permite alterar a senha e sair. Todo campo de senha tem botão "Ver".
11. **Listas para datas especiais**: além da lista do dia a dia, a família cria listas para ocasiões (Natal, Ano Novo, Páscoa, Aniversário, Confraternização, Dia das Mães, Dia dos Pais, Festa Junina, Churrasco ou outra), com nome e data prevista do evento (tabela `compras_ocasioes`; `ocasiao_id` em `compras_lista` e `compras_compras`). Ao iniciar a compra escolhe-se a lista; o histórico mostra a ocasião. Ocasiões cujo evento foi há mais de 12 meses são apagadas pela limpeza automática.

## Arquitetura

- **Frontend**: um único `index.html` com HTML, CSS e JavaScript puro, usando `@supabase/supabase-js@2` via CDN (jsdelivr). Sem build.
- **Backend**: Supabase (Postgres + Auth). Tabelas com prefixo `compras_`: `familias`, `usuarios`, `categorias`, `itens`, `mercados`, `ocasioes`, `lista`, `compras`, `compra_itens`. Funções `compras_autorizado()`, `compras_admin()`, `compras_superadmin()`, `compras_familia()` e `compras_minhas_familias()` (security definer) usadas nas políticas RLS.
- **Hospedagem**: GitHub Pages servindo a branch `main`, pasta raiz.

## Passos de implantação

1. Crie o repositório no GitHub (público, para o Pages gratuito) com os arquivos do repositório de referência.
2. Crie um projeto Supabase. Atenção: o plano gratuito permite **2 projetos ativos por organização**; se eu já tiver 2, me pergunte antes se devo pausar um ou usar plano pago.
3. Rode `supabase/schema.sql` e depois `supabase/seed.sql`. No seed, **troque o nome da família e os e-mails de `compras_usuarios`** pelos meus (o meu como `admin = true` e `superadmin = true`).
4. Pegue a URL do projeto e a chave publicável (`sb_publishable_...`) e coloque nas constantes `SUPABASE_URL` e `SUPABASE_KEY` do `index.html`. Nunca use a chave `service_role` no frontend.
5. Ative o GitHub Pages (Settings > Pages > Branch `main`, `/ (root)`).
6. No painel do Supabase, em **Authentication > URL Configuration**, coloque o endereço do GitHub Pages como **Site URL**. Sem isso, os links de e-mail (confirmação e redefinição de senha) voltam para `localhost:3000`.
7. Em **Authentication > Providers > Email**, desligue **Confirm email** (a segurança vem da tabela de autorizados + RLS) ou mantenha ligado e garanta que o passo 6 foi feito.
8. Rode os avisos de segurança do Supabase (advisors) e confira: os avisos sobre `compras_autorizado`/`compras_admin`/`compras_superadmin`/`compras_familia`/`compras_minhas_familias` serem executáveis por usuários logados são esperados.

## Armadilhas que já aconteceram (não repita)

- **Não abra o app dentro de visualizadores** (prévia do Claude, artefatos, visualizador de arquivos): eles bloqueiam conexões externas e o login falha sem chegar ao Supabase. Teste sempre pelo endereço do GitHub Pages.
- **Login que "não entra" com a senha certa**: no `onAuthStateChange`, não use uma flag que ignore o `SIGNED_IN` depois do `INITIAL_SESSION` sem sessão. Reinicie o app sempre que o e-mail da sessão mudar, e nunca chame funções do Supabase direto dentro do callback (use `setTimeout`).
- **Link de redefinição**: detecte `type=recovery` na URL **antes** de criar o cliente Supabase, porque a biblioteca limpa o `#` da URL.
- **Trigger em `auth.users`**: alterações no schema `auth` pedem confirmação no Supabase; se a confirmação não aparecer, use as configurações do painel (passos 6 e 7) em vez de insistir.
- Escape todo texto vindo do banco antes de inserir no HTML (função `esc`).

## Como quero que você trabalhe

- Fale comigo em português, de forma simples; não sou programador.
- Antes de qualquer custo ou ação irreversível (projeto pago, pausar/apagar projeto, apagar dados), me pergunte.
- Depois de implantar, me mande o link do app e diga o que eu preciso fazer no painel.
- Para novas funções, mantenha o app em um único `index.html`, faça mudanças no banco por migrações SQL versionadas em `supabase/`, e teste no celular (largura 375px).
