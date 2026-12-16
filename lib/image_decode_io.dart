import 'dart:io';
import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'barcode_payload.dart';
import 'image_decode_result.dart';

Future<List<ImageDecodeResult>?> pickAndDecodeImage({
  void Function()? onBeginDecode,
  void Function(Uint8List bytes)? onImage,
}) async {
  final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
  if (picked == null) return null;
  onBeginDecode?.call();
  final bytes = await picked.readAsBytes();
  if (bytes.isNotEmpty) onImage?.call(bytes);
  return _decodePath(picked.path);
}

Future<List<ImageDecodeResult>> decodeImageBytes(
  Uint8List bytes, {
  String mime = 'image/png',
}) async {
  if (bytes.isEmpty) return const [];
  final ext = _extensionForMime(mime);
  final file = File(
    '${Directory.systemTemp.path}/readdm_${DateTime.now().microsecondsSinceEpoch}.$ext',
  );
  await file.writeAsBytes(bytes, flush: true);
  try {
    return await _decodePath(file.path);
  } finally {
    try {
      if (file.existsSync()) await file.delete();
    } catch (_) {}
  }
}

Future<List<ImageDecodeResult>> _decodePath(String path) async {
  if (path.isEmpty) return const [];
  // Gọi thẳng platform để không tạo controller thứ hai — dispose controller
  // đó có thể tắt camera đang mở.
  final capture = await MobileScannerPlatform.instance.analyzeImage(
    path,
    formats: const [BarcodeFormat.dataMatrix],
  );
  if (capture == null) return const [];
  final hits = <ImageDecodeResult>[];
  for (final barcode in capture.barcodes) {
    if (barcode.format != BarcodeFormat.dataMatrix &&
        barcode.format != BarcodeFormat.unknown) {
      continue;
    }
    final text = extractBarcodePayload(barcode);
    if (text == null || text.isEmpty) continue;
    hits.add(ImageDecodeResult(text: text, engine: 'mobile_scanner'));
  }
  return uniqueImageHits(hits);
}

String _extensionForMime(String mime) {
  final lower = mime.toLowerCase();
  if (lower.contains('png')) return 'png';
  if (lower.contains('webp')) return 'webp';
  if (lower.contains('gif')) return 'gif';
  if (lower.contains('bmp')) return 'bmp';
  return 'jpg';
}
