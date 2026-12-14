import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/qr_camera.dart';

void main() {
  final invite = jsonEncode({'version': 1, 'port': 17777, 'invitation': 'A' * 43, 'pin': 'a' * 64, 'host': '192.168.1.2'});
  test('the QR invite check matches local-sync-ui.js isInvite', () {
    expect(isMihrabInvite(invite), isTrue);
    expect(isMihrabInvite('{"version":2}'), isFalse);
    expect(isMihrabInvite('hello'), isFalse);
  });
  test('the text code decodes like decodeInvite, ignoring spaces and direction marks', () {
    final code = 'mihrab1.${base64Url.encode(utf8.encode(invite)).replaceAll('=', '')}';
    expect(decodeMihrabTextCode(' ${code.substring(0, 20)}‏ ${code.substring(20)} '), invite);
    expect(() => decodeMihrabTextCode('{"version":1}'), throwsA('رمز الربط النصي غير صالح.'));
  });
}
