// Browser-only helpers: download a text/HTML/CSV/JSON file, and open a
// printable HTML document so the user can print it or "Save as PDF"
// from the browser print dialog. No extra packages needed.
// ignore_for_file: deprecated_member_use, avoid_web_libraries_in_flutter
import 'dart:html' as html;

bool get canPrintOrDownload => true;

/// Trigger a browser download of [content] as [filename].
Future<bool> downloadTextFile(String filename, String content,
    {String mimeType = 'text/plain'}) async {
  try {
    final blob = html.Blob([content], mimeType);
    final url = html.Url.createObjectUrlFromBlob(blob);
    final anchor = html.AnchorElement(href: url)
      ..download = filename
      ..style.display = 'none';
    html.document.body?.append(anchor);
    anchor.click();
    anchor.remove();
    html.Url.revokeObjectUrl(url);
    return true;
  } catch (_) {
    return false;
  }
}

/// Open [htmlContent] in a new tab and start the print dialog
/// (print, or Save as PDF). Returns false when the popup was blocked,
/// so the caller can fall back to downloading/copying the HTML.
Future<bool> printHtmlDocument(String htmlContent) async {
  try {
    final blob = html.Blob([htmlContent], 'text/html');
    final url = html.Url.createObjectUrlFromBlob(blob);
    final win = html.window.open(url, '_blank');
    // A blocked popup yields a closed/about:blank window in some
    // browsers; the caller falls back to copying the HTML.
    if (win.closed == true) {
      html.Url.revokeObjectUrl(url);
      return false;
    }
    // Give the new tab a moment to render before printing. The blob URL
    // is revoked later so the tab can still reload/print.
    Future.delayed(const Duration(milliseconds: 600), () {
      try {
        (win as html.Window).print();
      } catch (_) {
        // Tab may have been closed; the document is still open for
        // manual Ctrl+P if not.
      }
    });
    Future.delayed(const Duration(minutes: 2), () {
      html.Url.revokeObjectUrl(url);
    });
    return true;
  } catch (_) {
    return false;
  }
}

/// Open an external https link (WhatsApp / Maps) in a new tab.
/// Only https URLs are opened; anything else returns false so the
/// caller can fall back to copying.
Future<bool> openExternalUrl(String url) async {
  try {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https') return false;
    final win = html.window.open(url, '_blank');
    return win.closed != true;
  } catch (_) {
    return false;
  }
}
