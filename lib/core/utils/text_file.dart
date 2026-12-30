// Download / print text documents (receipts, CSV, JSON backup).
// Real implementation on web; on other platforms these return false
// and callers fall back to copying to the clipboard.
export 'text_file_stub.dart' if (dart.library.html) 'text_file_web.dart';
