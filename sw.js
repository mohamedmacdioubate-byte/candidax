const CACHE_NAME = 'candidax-v40';
const ASSETS = [
  '/',
  '/index.html',
  '/app.html',
  '/manifest.json',
  '/icon-192.png',
  '/icon-512.png',
  'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2',
  'https://fonts.googleapis.com/css2?family=Fraunces:opsz,wght@9..144,400;9..144,600;9..144,700&family=Inter:wght@400;500;600;700&family=JetBrains+Mono:wght@400;500&display=swap'
];

// Installation — mise en cache de l'app complète (marketing + application)
// pour permettre une utilisation 100% hors ligne une fois visitée.
// Chaque ressource est mise en cache indépendamment : si l'une d'elles
// échoue (ex: police externe injoignable), les autres sont quand même
// conservées au lieu de tout annuler (comportement par défaut de addAll).
self.addEventListener('install', function(e) {
  e.waitUntil(
    caches.open(CACHE_NAME).then(function(cache) {
      return Promise.all(ASSETS.map(function(url) {
        return cache.add(url).catch(function(err) {
          console.log('Ressource non mise en cache :', url, err);
        });
      }));
    })
  );
  // Première installation : activation immédiate. Mise à jour : on attend que l'utilisateur accepte (message SKIP_WAITING).
  if (!self.registration.active) self.skipWaiting();
});

// Activation — suppression des anciens caches
self.addEventListener('activate', function(e) {
  e.waitUntil(
    caches.keys().then(function(keys) {
      return Promise.all(
        keys.filter(function(key) { return key !== CACHE_NAME; })
            .map(function(key) { return caches.delete(key); })
      );
    })
  );
  self.clients.claim();
});

// Fetch
// - Requêtes vers un autre domaine (Supabase, IA, polices, etc.) : on ne les
//   intercepte PAS du tout, elles partent normalement vers le réseau. Les
//   intercepter cassait les appels d'authentification Supabase et affichait
//   à tort un message "offline" lors de la création de compte.
// - Pages HTML de notre site (navigation) : réseau en priorité pour rester
//   à jour, secours sur le cache si hors ligne (app.html reste app.html
//   hors ligne, pas de redirection vers l'accueil).
// - Reste des assets de notre site (CSS, icônes, manifest) : cache en
//   priorité, réseau en secours.
self.addEventListener('fetch', function(e) {
  var req = e.request;
  var url = new URL(req.url);

  // Requête vers un autre domaine que le nôtre : on laisse passer tel quel.
  if (url.origin !== self.location.origin) {
    // Seules les bibliothèques et polices statiques sont mises en cache (jamais Supabase ni aucune API).
    var STATIC_HOSTS = ['cdn.jsdelivr.net','unpkg.com','cdnjs.cloudflare.com','fonts.googleapis.com','fonts.gstatic.com'];
    if (req.method === 'GET' && STATIC_HOSTS.indexOf(url.hostname) !== -1) {
      e.respondWith(
        caches.open(CACHE_NAME).then(function(cache) {
          return cache.match(req).then(function(cached) {
            var net = fetch(req).then(function(resp) {
              if (resp && (resp.status === 200 || resp.type === 'opaque')) cache.put(req, resp.clone());
              return resp;
            }).catch(function() { return cached; });
            return cached || net;
          });
        })
      );
    }
    return;
  }

  // Application Founder (/founder ou founder.*) : jamais de cache ni de mode hors ligne — réseau uniquement.
  if (url.pathname.indexOf('/founder') === 0 || /^founder\./i.test(url.hostname)) return;

  // Notre propre API serverless (/api/ai.js) : réseau uniquement.
  if (url.pathname.indexOf('/api/') === 0) {
    e.respondWith(fetch(req).catch(function() {
      return new Response('{"error":"offline"}', { headers: {'Content-Type':'application/json'}, status: 503 });
    }));
    return;
  }

  if (req.mode === 'navigate') {
    var isApp = url.pathname.indexOf('app.html') !== -1;
    var key = isApp ? '/app.html' : (url.pathname === '/' ? '/index.html' : req);
    e.respondWith(
      new Promise(function(resolve, reject) {
        var done = false;
        var fromCache = function() {
          return caches.match(key, { ignoreSearch: true }).then(function(c) {
            return c || caches.match(isApp ? '/app.html' : '/index.html', { ignoreSearch: true });
          });
        };
        // Réseau lent ou absent : après 3,5 s on ouvre la version enregistrée
        var t = setTimeout(function() {
          fromCache().then(function(c) { if (c && !done) { done = true; resolve(c); } });
        }, 3500);
        fetch(req).then(function(response) {
          clearTimeout(t);
          if (response && response.status === 200 && response.type === 'basic') {
            var clone = response.clone();
            caches.open(CACHE_NAME).then(function(cache) { cache.put(isApp ? '/app.html' : (url.pathname === '/' ? '/index.html' : req), clone); });
          }
          if (!done) { done = true; resolve(response); }
        }).catch(function() {
          clearTimeout(t);
          fromCache().then(function(c) { if (!done) { done = true; c ? resolve(c) : reject(new Error('offline')); } });
        });
      })
    );
    return;
  }

  // Assets locaux (CSS, polices, icônes, manifest) — Cache First
  e.respondWith(
    caches.match(req).then(function(cached) {
      if (cached) return cached;
      return fetch(req).then(function(response) {
        if (!response || response.status !== 200 || response.type === 'opaque') return response;
        var clone = response.clone();
        caches.open(CACHE_NAME).then(function(cache) { cache.put(req, clone); });
        return response;
      }).catch(function() {
        return caches.match('/index.html');
      });
    })
  );
});

// Message de mise à jour
self.addEventListener('message', function(e) {
  if (e.data && e.data.type === 'SKIP_WAITING') self.skipWaiting();
});
