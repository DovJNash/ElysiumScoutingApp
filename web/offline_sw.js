// Offline cache for the website (V1.4.7).
//
// Flutter's own service worker is deprecated and only removes itself, so
// without this file the website could not open without internet. Every
// file of the app is saved in the browser the first time it is opened
// online. After that:
//  * online: files come from the server (so a new version shows up right
//    after it is deployed) and the saved copy is refreshed;
//  * offline, or the server does not answer within a few seconds: the saved
//    copy is used, so the app still opens and works with its saved data.
// Only this website's own files are handled; requests to the server
// (Supabase) and The Blue Alliance are never cached here.
'use strict';

const CACHE = 'elysium-app-v1';
const NETWORK_TIMEOUT_MS = 4000;
// The server is there, but a file (the app itself, after a new version) takes
// long to arrive.
const DOWNLOAD_TIMEOUT_MS = 15000;

// After the server did not answer, the saved copies are used at once for this
// long. Else every file would wait for its own time limit (V3.1.2). It also
// keeps a new version's files away from an old one that is starting.
const OFFLINE_FOR_MS = 30000;
let offlineUntil = 0;

// The app shell, saved when the worker is installed. Fonts, images and the
// rest are saved as the app loads them.
const SHELL = [
  './',
  'index.html',
  'flutter_bootstrap.js',
  'flutter.js',
  'main.dart.js',
  'manifest.json',
  'favicon.png',
  'icons/Icon-192.png',
  'assets/AssetManifest.bin.json',
  'assets/AssetManifest.bin',
  'assets/FontManifest.json',
  'assets/fonts/MaterialIcons-Regular.otf',
  'assets/fonts/fallback/Roboto-Regular.ttf',
  'assets/assets/fonts/rubik/Rubik-Regular.ttf',
  'assets/assets/fonts/rubik/Rubik-Medium.ttf',
  'assets/assets/fonts/rubik/Rubik-SemiBold.ttf',
  'assets/assets/fonts/rubik/Rubik-Bold.ttf',
  'assets/assets/images/elysium_full.png',
  'assets/assets/images/elysium_full_white.png',
  'assets/assets/images/elysium_icon.png',
  'assets/assets/images/elysium_icon_white.png',
  'assets/assets/images/start_position_field.png',
  'assets/assets/images/ftc_2026_field.webp',
  'assets/assets/images/FE-2026-_REBUILT_Playing_Field_With_Fuel_With_Background.png',
  // The questions of every form: without them no form opens offline.
  'assets/assets/forms/frc-2026-match.json',
  'assets/assets/forms/frc-2026-super.json',
  'assets/assets/forms/frc-2026-pit.json',
  'assets/assets/forms/ftc-2026-match.json',
  'assets/assets/forms/ftc-2026-match-v2.json',
  'assets/assets/forms/ftc-2026-match-v3.json',
  'assets/assets/competitions.json',
  'assets/assets/offline/tba_snapshot.json',
  // FTC (V2.0, V2.1): the BTJ logo, the Israeli FTC teams, and the FTC
  // events, teams, matches and rankings (from FTCScout).
  'assets/assets/images/btj_logo.jpg',
  'assets/assets/ftc_israel_teams.json',
  'assets/assets/offline/ftc_snapshot.json',
  // Team logos bundled in the app (V1.5), so they show offline too.
  'assets/assets/offline/avatars/1574.png',
  'assets/assets/offline/avatars/1577.png',
  'assets/assets/offline/avatars/1580.png',
  'assets/assets/offline/avatars/1690.png',
  'assets/assets/offline/avatars/1937.png',
  'assets/assets/offline/avatars/1942.png',
  'assets/assets/offline/avatars/1943.png',
  'assets/assets/offline/avatars/1954.png',
  'assets/assets/offline/avatars/2212.png',
  'assets/assets/offline/avatars/2230.png',
  'assets/assets/offline/avatars/2231.png',
  'assets/assets/offline/avatars/2630.png',
  'assets/assets/offline/avatars/2679.png',
  'assets/assets/offline/avatars/3065.png',
  'assets/assets/offline/avatars/3075.png',
  'assets/assets/offline/avatars/3083.png',
  'assets/assets/offline/avatars/3211.png',
  'assets/assets/offline/avatars/3316.png',
  'assets/assets/offline/avatars/3388.png',
  'assets/assets/offline/avatars/4338.png',
  'assets/assets/offline/avatars/4416.png',
  'assets/assets/offline/avatars/4586.png',
  'assets/assets/offline/avatars/4590.png',
  'assets/assets/offline/avatars/4661.png',
  'assets/assets/offline/avatars/4744.png',
  'assets/assets/offline/avatars/5614.png',
  'assets/assets/offline/avatars/5635.png',
  'assets/assets/offline/avatars/5715.png',
  'assets/assets/offline/avatars/5928.png',
  'assets/assets/offline/avatars/5951.png',
  'assets/assets/offline/avatars/5987.png',
  'assets/assets/offline/avatars/5990.png',
  'assets/assets/offline/avatars/6104.png',
  'assets/assets/offline/avatars/6230.png',
  'assets/assets/offline/avatars/6738.png',
  'assets/assets/offline/avatars/7039.png',
  'assets/assets/offline/avatars/7112.png',
  'assets/assets/offline/avatars/7845.png',
  'assets/assets/offline/avatars/8175.png',
  'assets/assets/offline/avatars/8223.png',
  'assets/assets/offline/avatars/9303.png',
  'assets/assets/offline/avatars/9738.png',
  'assets/assets/offline/avatars/9739.png',
  'assets/assets/offline/avatars/9740.png',
  'assets/assets/offline/avatars/10935.png',
  'assets/shaders/ink_sparkle.frag',
  'assets/shaders/stretch_effect.frag',
  'canvaskit/canvaskit.js',
  'canvaskit/canvaskit.wasm',
  'canvaskit/chromium/canvaskit.js',
  'canvaskit/chromium/canvaskit.wasm',
];

self.addEventListener('install', (event) => {
  event.waitUntil(
    (async () => {
      const cache = await caches.open(CACHE);
      // One missing file must not stop the others from being saved.
      await Promise.allSettled(
        SHELL.map((path) =>
          fetch(new Request(path, { cache: 'reload' })).then((response) =>
            response.ok ? cache.put(path === './' ? 'index.html' : path, response) : null,
          ),
        ),
      );
      await self.skipWaiting();
    })(),
  );
});

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const key of await caches.keys()) {
        if (key !== CACHE) await caches.delete(key);
      }
      await self.clients.claim();
    })(),
  );
});

function withTimeout(promise, ms) {
  return new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('timeout')), ms);
    promise.then(
      (value) => { clearTimeout(timer); resolve(value); },
      (error) => { clearTimeout(timer); reject(error); },
    );
  });
}

self.addEventListener('fetch', (event) => {
  const request = event.request;
  if (request.method !== 'GET') return;
  const url = new URL(request.url);
  if (url.origin !== self.location.origin) return;
  // The update check must see the server's version, never a saved one.
  if (url.pathname.endsWith('/version.json')) return;

  const navigation = request.mode === 'navigate';
  // Pages of the app (any path, it is a single-page app) are index.html.
  const key = navigation ? 'index.html' : url.pathname.replace(/^\//, '') || 'index.html';

  event.respondWith(
    (async () => {
      const cache = await caches.open(CACHE);
      const answer = fetch(request);
      const network = answer.then(async (response) => {
        if (response.ok && response.type === 'basic') {
          await cache.put(key, response.clone());
        }
        return response;
      });
      if (Date.now() < offlineUntil) {
        const saved = await cache.match(key);
        if (saved) {
          event.waitUntil(network.catch(() => null));
          return saved;
        }
      }
      try {
        await withTimeout(answer, NETWORK_TIMEOUT_MS);
        return await withTimeout(network, DOWNLOAD_TIMEOUT_MS);
      } catch (_) {
        offlineUntil = Date.now() + OFFLINE_FOR_MS;
        const saved = await cache.match(key);
        if (saved) {
          // Still save the server's copy if it arrives later.
          event.waitUntil(network.catch(() => null));
          return saved;
        }
        return network; // nothing saved: wait for the server after all
      }
    })(),
  );
});
