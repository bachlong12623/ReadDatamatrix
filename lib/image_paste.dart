import 'dart:typed_data';

import 'image_paste_stub.dart'
    if (dart.library.js_interop) 'image_paste_web.dart'
    as impl;

/// Lắng nghe Ctrl/Cmd+V khi clipboard có ảnh.
/// Trả về hàm gỡ listener. Trên mobile đây là no-op.
void Function() listenForPastedImages(
  void Function(Uint8List bytes, String mime) onImage,
) => impl.listenForPastedImages(onImage);
