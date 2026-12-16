/// Kết quả quét ảnh tĩnh.
class ImageDecodeResult {
  const ImageDecodeResult({required this.text, this.variant, this.engine});

  final String text;
  final String? variant;
  final String? engine;

  String get label {
    final parts = <String>[];
    if (engine != null && engine!.isNotEmpty) parts.add(engine!);
    if (variant != null && variant!.isNotEmpty) parts.add(variant!);
    return parts.isEmpty ? text : parts.join(' · ');
  }
}

/// Giữ lần xuất hiện đầu của mỗi payload. Không gộp hai mã GS1 khác nhau.
List<ImageDecodeResult> uniqueImageHits(Iterable<ImageDecodeResult> hits) {
  final seen = <String>{};
  final out = <ImageDecodeResult>[];
  for (final hit in hits) {
    if (hit.text.isEmpty || !seen.add(hit.text)) continue;
    out.add(hit);
  }
  return out;
}
