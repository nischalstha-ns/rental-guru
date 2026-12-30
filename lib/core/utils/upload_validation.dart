/// Content sniffing for uploads. The file name / caller-supplied MIME
/// type is never trusted: the actual magic bytes decide the stored
/// extension and content type, so an HTML/SVG/executable payload cannot
/// be stored under an image name (stored-XSS / content-type confusion
/// when an admin later opens the file).
class SniffedFile {
  final String mimeType;
  final String extension;
  const SniffedFile(this.mimeType, this.extension);
}

/// JPEG / PNG / PDF only (the user-documents bucket allowlist).
SniffedFile? sniffDocument(List<int> bytes) {
  if (bytes.length < 4) return null;
  if (bytes[0] == 0xff && bytes[1] == 0xd8 && bytes[2] == 0xff) {
    return const SniffedFile('image/jpeg', '.jpg');
  }
  if (bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4e &&
      bytes[3] == 0x47) {
    return const SniffedFile('image/png', '.png');
  }
  // %PDF
  if (bytes[0] == 0x25 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x44 &&
      bytes[3] == 0x46) {
    return const SniffedFile('application/pdf', '.pdf');
  }
  return null;
}

/// JPEG / PNG / WebP only (the user-avatars bucket allowlist).
SniffedFile? sniffImage(List<int> bytes) {
  final doc = sniffDocument(bytes);
  if (doc != null && doc.mimeType != 'application/pdf') return doc;
  if (bytes.length >= 12 &&
      bytes[0] == 0x52 &&
      bytes[1] == 0x49 &&
      bytes[2] == 0x46 &&
      bytes[3] == 0x46 && // RIFF
      bytes[8] == 0x57 &&
      bytes[9] == 0x45 &&
      bytes[10] == 0x42 &&
      bytes[11] == 0x50) {
    // WEBP
    return const SniffedFile('image/webp', '.webp');
  }
  return null;
}
