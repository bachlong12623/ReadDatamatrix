import 'package:flutter_test/flutter_test.dart';
import 'package:read_datamatrix/image_decode_result.dart';

void main() {
  test('uniqueImageHits keeps the first engine and the original order', () {
    const first = ImageDecodeResult(text: 'AAA', engine: 'zxing');
    const second = ImageDecodeResult(text: 'BBB', engine: 'rxing');
    const duplicate = ImageDecodeResult(text: 'AAA', engine: 'other');

    final hits = uniqueImageHits([first, second, duplicate]);

    expect(hits.map((hit) => hit.text), ['AAA', 'BBB']);
    expect(hits.first.engine, 'zxing');
  });

  test('uniqueImageHits does not merge different GS1 payloads', () {
    const gs = '\x1D';
    final hits = uniqueImageHits([
      const ImageDecodeResult(text: 'P1${gs}T1'),
      const ImageDecodeResult(text: 'P1${gs}T2'),
      const ImageDecodeResult(text: ''),
    ]);

    expect(hits, hasLength(2));
    expect(hits[0].text, 'P1${gs}T1');
    expect(hits[1].text, 'P1${gs}T2');
  });
}
