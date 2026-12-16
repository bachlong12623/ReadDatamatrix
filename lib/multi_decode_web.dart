import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart';

import 'multi_decode.dart';

@JS('ReadDatamatrixMultiDecoder.decodeParallel')
external JSPromise<JSAny?> _jsDecodeParallel(
  ImageData imageData,
  JSObject options,
);

@JS('ReadDatamatrixMultiDecoder.ensureZxing')
external JSPromise<JSAny?> _jsEnsureZxing();

@JS('ReadDatamatrixMultiDecoder.ensureRxing')
external JSPromise<JSAny?> _jsEnsureRxing();

Future<void> ensureMultiDecoders() async {
  try {
    await _jsEnsureZxing().toDart;
    await _jsEnsureRxing().toDart;
  } catch (_) {
    // rxing optional
  }
}

Future<List<MultiDecodeHit>> decodeImageDataParallel(
  Object imageData, {
  bool thorough = false,
}) async {
  final opts = JSObject();
  opts.setProperty('thorough'.toJS, thorough.toJS);

  final raw = await _jsDecodeParallel(imageData as ImageData, opts).toDart;
  if (raw == null || raw.isUndefinedOrNull) return const [];

  final items = <JSAny?>[];
  if (raw.isA<JSArray>()) {
    items.addAll((raw as JSArray).toDart);
  } else {
    items.add(raw);
  }

  final hits = <MultiDecodeHit>[];
  final seen = <String>{};
  for (final item in items) {
    final hit = _hitFrom(item);
    if (hit == null || !seen.add(hit.text)) continue;
    hits.add(hit);
  }
  return hits;
}

MultiDecodeHit? _hitFrom(JSAny? item) {
  if (item == null || item.isUndefinedOrNull || !item.isA<JSObject>()) {
    return null;
  }
  final obj = item as JSObject;
  final textVal = obj.getProperty<JSAny?>('text'.toJS);
  if (textVal == null || !textVal.isA<JSString>()) return null;
  final text = (textVal as JSString).toDart;
  if (text.isEmpty) return null;
  final engineVal = obj.getProperty<JSAny?>('engine'.toJS);
  final engine = engineVal != null && engineVal.isA<JSString>()
      ? (engineVal as JSString).toDart
      : 'unknown';
  return MultiDecodeHit(text: text, engine: engine);
}
