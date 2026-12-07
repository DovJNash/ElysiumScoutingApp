{{flutter_js}}
{{flutter_build_config}}

// V1.4.7: no Flutter service worker (it is deprecated and only removes
// itself). The website's offline cache is offline_sw.js instead.
_flutter.loader.load();

if ('serviceWorker' in navigator) {
  window.addEventListener('load', () => {
    navigator.serviceWorker.register('offline_sw.js').catch((error) => {
      console.warn('The offline cache could not start:', error);
    });
  });
}
