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
  'assets/assets/competitions.json',
  'assets/assets/offline/tba_snapshot.json',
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
      const network = fetch(request).then(async (response) => {
        if (response.ok && response.type === 'basic') {
          await cache.put(key, response.clone());
        }
        return response;
      });
      try {
        return await withTimeout(network, NETWORK_TIMEOUT_MS);
      } catch (_) {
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
