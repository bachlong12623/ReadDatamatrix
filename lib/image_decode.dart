import 'dart:typed_data';

import 'image_decode_result.dart';
import 'image_decode_io.dart'
    if (dart.library.js_interop) 'image_decode_web.dart'
    as impl;

export 'image_decode_result.dart';

/// Chọn ảnh từ thư viện / file và đọc mọi Data Matrix trong ảnh.
///
/// `null` khi người dùng đóng hộp thoại mà không chọn file.
Future<List<ImageDecodeResult>?> pickAndDecodeImage({
  void Function()? onBeginDecode,
  void Function(Uint8List bytes)? onImage,
}) =>
    impl.pickAndDecodeImage(onBeginDecode: onBeginDecode, onImage: onImage);

/// Đọc mọi Data Matrix trong bytes của một ảnh (dùng cho Ctrl/Cmd+V).
Future<List<ImageDecodeResult>> decodeImageBytes(
  Uint8List bytes, {
  String mime = 'image/png',
}) => impl.decodeImageBytes(bytes, mime: mime);
