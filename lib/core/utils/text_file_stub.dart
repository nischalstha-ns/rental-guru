/// Non-web fallback: there is no browser print/download here, so callers
/// copy the text/HTML to the clipboard instead. Returns false to say so.
Future<bool> downloadTextFile(String filename, String content,
        {String mimeType = 'text/plain'}) async =>
    false;

Future<bool> printHtmlDocument(String html) async => false;

bool get canPrintOrDownload => false;

/// Non-web: no browser to open links in; callers copy instead.
Future<bool> openExternalUrl(String url) async => false;
