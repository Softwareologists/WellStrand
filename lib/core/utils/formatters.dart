String formatByteSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024.0;
  if (kb < 1024) return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
  final mb = kb / 1024.0;
  return '${mb.toStringAsFixed(1)} MB';
}

String formatCount(int count, String singular, [String? plural]) =>
    '$count ${count == 1 ? singular : (plural ?? '${singular}s')}';

String sanitizeFileName(
  String raw, {
  String fallback = 'export',
  String separator = '_',
}) {
  final escaped = RegExp.escape(separator);
  final cleaned = raw
      .trim()
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), separator)
      .replaceAll(RegExp('^$escaped+|$escaped+\$'), '');
  return cleaned.isEmpty ? fallback : cleaned;
}
