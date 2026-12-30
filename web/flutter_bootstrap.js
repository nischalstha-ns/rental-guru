{{flutter_js}}
{{flutter_build_config}}

// Custom bootstrap: deliberately NO serviceWorkerSettings. Flutter's own
// service worker is deprecated and, with the generated bootstrap, was
// never registered for first-time visitors — so the app claimed PWA
// behaviour it did not have. Instead index.html registers our own
// sw.js (honest, network-first shell caching; see that file).
_flutter.loader.load();
