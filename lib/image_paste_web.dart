import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart';

/// Bắt sự kiện paste ở capture phase để nhận ảnh trước khi Flutter nuốt phím.
void Function() listenForPastedImages(
  void Function(Uint8List bytes, String mime) onImage,
) {
  final sub = _PasteSubscription(onImage);
  return sub.cancel;
}

class _PasteSubscription {
  _PasteSubscription(this._onImage) {
    _listener = ((Event event) {
      unawaited(_handle(event));
    }).toJS;
    window.addEventListener('paste', _listener, true.toJS);
  }

  final void Function(Uint8List bytes, String mime) _onImage;
  late final JSFunction _listener;
  var _cancelled = false;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    window.removeEventListener('paste', _listener, true.toJS);
  }

  Future<void> _handle(Event event) async {
    if (_cancelled) return;
    if (_typingTarget(event)) return;

    final clipboard = (event as ClipboardEvent).clipboardData;
    if (clipboard == null) return;
    final file = _firstImage(clipboard);
    if (file == null) return;

    event.preventDefault();
    try {
      final buffer = await file.arrayBuffer().toDart;
      if (_cancelled) return;
      final bytes = Uint8List.fromList(buffer.toDart.asUint8List());
      if (bytes.isEmpty) return;
      final mime = file.type.isEmpty ? 'image/png' : file.type;
      _onImage(bytes, mime);
    } catch (_) {
      // Ảnh clipboard hỏng — người dùng vẫn quét được bằng nút chọn file.
    }
  }

  bool _typingTarget(Event event) {
    if (_isTextTarget(event.target)) return true;
    return _isTextTarget(document.activeElement);
  }

  bool _isTextTarget(EventTarget? target) {
    if (target == null) return false;
    if (target.isA<HTMLInputElement>() || target.isA<HTMLTextAreaElement>()) {
      return true;
    }
    if (target.isA<HTMLElement>()) {
      return (target as HTMLElement).isContentEditable;
    }
    return false;
  }

  File? _firstImage(DataTransfer data) {
    final items = data.items;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      if (item.kind != 'file') continue;
      final type = item.type;
      if (type.isNotEmpty && !type.startsWith('image/')) continue;
      final file = item.getAsFile();
      if (file != null) return file;
    }
    final files = data.files;
    for (var i = 0; i < files.length; i++) {
      final file = files.item(i);
      if (file == null) continue;
      if (file.type.startsWith('image/')) return file;
    }
    return null;
  }
}
