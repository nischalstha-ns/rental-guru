import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Web: trigger a real file download via a Blob URL + temporary anchor,
/// using only dart:js_interop (no extra package). Everything happens
/// locally in the browser; nothing is uploaded.
bool downloadTextFile(String filename, String contents) {
  try {
    final blobParts = [contents.toJS].toJS;
    final options = JSObject()
      ..setProperty('type'.toJS, 'application/json'.toJS);
    final blob =
        globalContext.callMethod<JSObject>('Blob'.toJS, blobParts, options);
    final urlApi = globalContext.getProperty<JSObject>('URL'.toJS);
    final url = urlApi.callMethod<JSString>('createObjectURL'.toJS, blob);
    final document = globalContext.getProperty<JSObject>('document'.toJS);
    final anchor =
        document.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
    anchor.setProperty('href'.toJS, url);
    anchor.setProperty('download'.toJS, filename.toJS);
    document
        .getProperty<JSObject>('body'.toJS)
        .callMethod<JSAny?>('appendChild'.toJS, anchor);
    anchor.callMethod<JSAny?>('click'.toJS);
    anchor.callMethod<JSAny?>('remove'.toJS);
    urlApi.callMethod<JSAny?>('revokeObjectURL'.toJS, url);
    return true;
  } catch (_) {
    return false;
  }
}
