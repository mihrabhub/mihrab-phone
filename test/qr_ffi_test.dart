import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/mihrab_core.dart';

void main() {
  test('the core QR entry point answers null for an image without a code', () {
    expect(MihrabCore.instance.decodeQr(Uint8List(64 * 64)..fillRange(0, 4096, 255), 64, 64), isNull);
    expect(MihrabCore.instance.decodeQr(Uint8List(3), 8, 8), isNull);
  });
}
