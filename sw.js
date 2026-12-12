// Service worker do app Lista de Compras.
// - Página (index.html): rede primeiro, para sempre pegar a versão nova; sem internet, usa a cópia guardada.
// - Ícones e manifest: cópia guardada, atualizada em segundo plano.
// - Fontes e a biblioteca do Supabase (versão fixa): cópia guardada primeiro.
// - Chamadas ao Supabase (dados e login) nunca passam pelo cache.
const CACHE = 'lista-compras-v1';
const ESSENCIAIS = [
  './',
  './manifest.webmanifest',
  './icons/icon-192.png',
  './icons/icon-512.png',
  './icons/apple-touch-icon.png',
  './icons/favicon-32.png',
  'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.45.4/dist/umd/supabase.min.js',
];
const ESTATICOS = ['cdn.jsdelivr.net', 'fonts.googleapis.com', 'fonts.gstatic.com'];

self.addEventListener('install', ev => {
  // Guarda um por um: se algum falhar (ex.: CDN fora do ar), o resto continua valendo
  ev.waitUntil((async () => {
    const c = await caches.open(CACHE);
    await Promise.all(ESSENCIAIS.map(u => c.add(u).catch(e => console.warn('Não guardou', u, e))));
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', ev => {
  ev.waitUntil((async () => {
    for (const k of await caches.keys()) if (k !== CACHE) await caches.delete(k);
    await self.clients.claim();
  })());
});

self.addEventListener('fetch', ev => {
  const req = ev.request;
  if (req.method !== 'GET') return;
  const url = new URL(req.url);

  // Abrir o app: rede primeiro, cópia guardada se estiver sem internet
  if (req.mode === 'navigate') {
    ev.respondWith((async () => {
      try {
        const res = await fetch(req, { cache: 'no-store' });
        if (res.ok) { const c = await caches.open(CACHE); await c.put('./', res.clone()); }
        return res;
      } catch {
        return (await caches.match('./')) || Response.error();
      }
    })());
    return;
  }

  const mesmoSite = url.origin === self.location.origin;
  // index.html buscado pelo aviso de "nova versão" (?v=...) vai sempre à rede
  if (mesmoSite && url.searchParams.has('v')) return;

  // Arquivos do próprio site (ícones, manifest): usa a cópia e atualiza em segundo plano
  if (mesmoSite && !url.pathname.endsWith('/sw.js')) {
    ev.respondWith((async () => {
      const c = await caches.open(CACHE), guardado = await c.match(req);
      const rede = fetch(req).then(res => { if (res.ok) c.put(req, res.clone()); return res; });
      if (guardado) { ev.waitUntil(rede.catch(() => {})); return guardado; }
      return rede;
    })());
    return;
  }
  // Fontes e biblioteca do Supabase (endereço com versão fixa): cópia guardada primeiro
  if (ESTATICOS.includes(url.hostname)) {
    ev.respondWith((async () => {
      const c = await caches.open(CACHE), guardado = await c.match(req);
      if (guardado) return guardado;
      const res = await fetch(req);
      if (res.ok || res.type === 'opaque') c.put(req, res.clone());
      return res;
    })());
  }
  // Demais (Supabase etc.): segue direto para a rede
});
