// Save text as a downloaded file where the platform supports it (web).
// Returns false elsewhere — callers then offer copy-to-clipboard instead.
export 'export_download_stub.dart'
    if (dart.library.js_interop) 'export_download_web.dart';
