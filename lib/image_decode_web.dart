import 'dart:async';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:web/web.dart';

import 'image_decode_result.dart';
import 'image_preprocess.dart';
import 'multi_decode_bridge.dart';

/// `null` khi người dùng đóng hộp chọn file.
Future<List<ImageDecodeResult>?> pickAndDecodeImage({
  void Function()? onBeginDecode,
  void Function(Uint8List bytes)? onImage,
}) async {
  final input = HTMLInputElement()
    ..type = 'file'
    ..accept = 'image/*'
    ..style.display = 'none';

  document.body?.appendChild(input);

  final completer = Completer<List<ImageDecodeResult>?>();
  var picked = false;
  var cleaned = false;
  Timer? giveUp;

  late final JSFunction changeFn;
  late final JSFunction cancelFn;

  void cleanup() {
    if (cleaned) return;
    cleaned = true;
    giveUp?.cancel();
    input.removeEventListener('change', changeFn);
    input.removeEventListener('cancel', cancelFn);
    input.remove();
  }

  void finish(List<ImageDecodeResult>? value) {
    if (completer.isCompleted) return;
    cleanup();
    completer.complete(value);
  }

  changeFn = ((Event _) {
    picked = true;
    unawaited(
      _handleFilePick(
        input,
        finish: finish,
        fail: (error, stack) {
          if (completer.isCompleted) return;
          cleanup();
          completer.completeError(error, stack);
        },
        onBeginDecode: onBeginDecode,
        onImage: onImage,
      ),
    );
  }).toJS;

  cancelFn = ((Event _) {
    if (!picked) finish(null);
  }).toJS;

  input.addEventListener('change', changeFn);
  input.addEventListener('cancel', cancelFn);
  // Dialog bị bỏ quên — không khóa nút quét vì spinner chỉ bật sau khi có file.
  giveUp = Timer(const Duration(minutes: 5), () {
    if (!picked) finish(null);
  });

  input.click();
  return completer.future;
}

Future<void> _handleFilePick(
  HTMLInputElement input, {
  required void Function(List<ImageDecodeResult>? value) finish,
  required void Function(Object error, StackTrace stack) fail,
  void Function()? onBeginDecode,
  void Function(Uint8List bytes)? onImage,
}) async {
  try {
    final files = input.files;
    if (files == null || files.length == 0) {
      finish(null);
      return;
    }
    final file = files.item(0);
    if (file == null) {
      finish(null);
      return;
    }
    onBeginDecode?.call();
    final buffer = await file.arrayBuffer().toDart;
    final bytes = Uint8List.fromList(buffer.toDart.asUint8List());
    if (bytes.isNotEmpty) onImage?.call(bytes);
    final url = URL.createObjectURL(file);
    try {
      finish(await _decodeImageUrl(url));
    } finally {
      URL.revokeObjectURL(url);
    }
  } catch (e, st) {
    fail(e, st);
  }
}

Future<List<ImageDecodeResult>> decodeImageBytes(
  Uint8List bytes, {
  String mime = 'image/png',
}) async {
  if (bytes.isEmpty) return const [];
  final type = mime.isEmpty ? 'image/png' : mime;
  final blob = Blob(
    [bytes.toJS].toJS as JSArray<BlobPart>,
    BlobPropertyBag(type: type),
  );
  final url = URL.createObjectURL(blob);
  try {
    return await _decodeImageUrl(url);
  } finally {
    URL.revokeObjectURL(url);
  }
}

Future<List<ImageDecodeResult>> _decodeImageUrl(String url) async {
  final img = HTMLImageElement()
    ..src = url
    ..decoding = 'async';

  await _waitImageLoad(img);

  final srcW = img.naturalWidth;
  final srcH = img.naturalHeight;
  if (srcW <= 0 || srcH <= 0) return const [];

  await ensureMultiDecoders();

  var w = srcW;
  var h = srcH;
  const maxEdge = 2400;
  final longEdge = math.max(w, h);
  if (longEdge > maxEdge) {
    final scale = maxEdge / longEdge;
    w = math.max(8, (w * scale).round());
    h = math.max(8, (h * scale).round());
  }

  final source = HTMLCanvasElement()
    ..width = w
    ..height = h;
  final sourceCtx = source.getContext('2d') as CanvasRenderingContext2D?;
  if (sourceCtx == null) return const [];
  sourceCtx.drawImage(img, 0, 0, w.toDouble(), h.toDouble());

  final hits = <ImageDecodeResult>[];

  void addHits(List<MultiDecodeHit> found, String variant) {
    for (final hit in found) {
      hits.add(
        ImageDecodeResult(text: hit.text, engine: hit.engine, variant: variant),
      );
    }
  }

  final full = sourceCtx.getImageData(0, 0, w, h);
  addHits(await decodeImageDataParallel(full, thorough: true), 'full');
  final quick = uniqueImageHits(hits);
  if (quick.isNotEmpty) return quick;

  final canvas = HTMLCanvasElement();
  final ctx = canvas.getContext('2d') as CanvasRenderingContext2D?;
  if (ctx == null) return const [];

  for (final variant in buildThoroughVariants()) {
    if (variant.niblack && w * h > 800 * 800) continue;
    final imageData = _renderVariant(ctx, canvas, source, w, h, variant);
    if (imageData == null) continue;
    addHits(
      await decodeImageDataParallel(imageData, thorough: false),
      variant.name,
    );
  }

  return uniqueImageHits(hits);
}

Future<void> _waitImageLoad(HTMLImageElement img) {
  final c = Completer<void>();
  img.onload = ((Event _) {
    if (!c.isCompleted) c.complete();
  }).toJS;
  img.onerror = ((Event _) {
    if (!c.isCompleted) c.completeError('Image load failed');
  }).toJS;
  if (img.complete && img.naturalWidth > 0) {
    c.complete();
  }
  return c.future;
}

ImageData _newImageData(int width, int height) => ImageData(width.toJS, height);

ImageData? _renderVariant(
  CanvasRenderingContext2D ctx,
  HTMLCanvasElement canvas,
  CanvasImageSource source,
  int srcW,
  int srcH,
  PreprocessVariant variant,
) {
  var cropW = (srcW * variant.cropScale).round().clamp(8, srcW);
  var cropH = (srcH * variant.cropScale).round().clamp(8, srcH);
  final sx = ((srcW - cropW) / 2).round();
  final sy = ((srcH - cropH) / 2).round();

  final padX = (cropW * variant.quietPad).round();
  final padY = (cropH * variant.quietPad).round();
  var outW = cropW + padX * 2;
  var outH = cropH + padY * 2;

  if (variant.upscale > 1.01) {
    outW = (outW * variant.upscale).round();
    outH = (outH * variant.upscale).round();
    cropW = (cropW * variant.upscale).round();
    cropH = (cropH * variant.upscale).round();
  }

  if (outW > 2800 || outH > 2800) return null;

  canvas.width = outW;
  canvas.height = outH;

  ctx.fillStyle = '#ffffff'.toJS;
  ctx.fillRect(0, 0, outW.toDouble(), outH.toDouble());
  ctx.drawImage(
    source,
    sx.toDouble(),
    sy.toDouble(),
    (srcW * variant.cropScale).round().toDouble(),
    (srcH * variant.cropScale).round().toDouble(),
    padX.toDouble(),
    padY.toDouble(),
    cropW.toDouble(),
    cropH.toDouble(),
  );

  var data = ctx.getImageData(0, 0, outW, outH);

  if (variant.niblack ||
      variant.contrast != 1.0 ||
      variant.brightness != 0 ||
      variant.sharpen ||
      variant.invert) {
    final rgba = data.data.toDart;
    final processed = processRgba(
      Uint8List.fromList(rgba),
      outW,
      outH,
      variant,
    );
    final out = _newImageData(outW, outH);
    final pixels = out.data.toDart;
    for (var i = 0; i < processed.length && i < pixels.length; i++) {
      pixels[i] = processed[i];
    }
    data = out;
  }

  return data;
}
