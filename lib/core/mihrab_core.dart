// Dart FFI binding to the Rust core (native/src/lib.rs). One JSON contract for every platform,
// identical to Tauri `core_execute` and the Android MihrabCore plugin.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

typedef _ExecuteNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _FreeNative = Void Function(Pointer<Utf8>);
typedef _FreeDart = void Function(Pointer<Utf8>);
typedef _QrNative = Pointer<Utf8> Function(Pointer<Uint8>, Size, Size);
typedef _QrDart = Pointer<Utf8> Function(Pointer<Uint8>, int, int);

class MihrabCoreException implements Exception {
  MihrabCoreException(this.message);
  final String message;
  @override
  String toString() => 'MihrabCore: $message';
}

class MihrabCore {
  MihrabCore._(DynamicLibrary lib)
      : _execute = lib.lookupFunction<_ExecuteNative, _ExecuteNative>('mihrab_execute'),
        _free = lib.lookupFunction<_FreeNative, _FreeDart>('mihrab_free'),
        _qr = lib.lookupFunction<_QrNative, _QrDart>('mihrab_qr_decode');

  static MihrabCore? _instance;
  static MihrabCore get instance => _instance ??= MihrabCore._(_open());

  final _ExecuteNative _execute;
  final _FreeDart _free;
  final _QrDart _qr;

  /// The text of the first QR code in a greyscale image (one byte per pixel), or null.
  String? decodeQr(Uint8List grey, int width, int height) {
    if (grey.length < width * height) return null;
    final input = malloc<Uint8>(grey.length);
    Pointer<Utf8> output = nullptr;
    try {
      input.asTypedList(grey.length).setAll(0, grey);
      output = _qr(input, width, height);
      return output == nullptr ? null : output.toDartString();
    } finally {
      malloc.free(input);
      if (output != nullptr) _free(output);
    }
  }

  static DynamicLibrary _open() {
    if (Platform.isAndroid) return DynamicLibrary.open('libmihrab_native.so');
    if (Platform.isWindows) {
      // Tests on the host point at the cargo build output; the app ships the DLL next to its executable.
      return DynamicLibrary.open(Platform.environment['MIHRAB_NATIVE_LIB'] ?? 'mihrab_native.dll');
    }
    throw UnsupportedError('Mihrab core is built for Android and Windows only');
  }

  /// Runs one core action; returns `data` or throws [MihrabCoreException].
  dynamic call(Map<String, Object?> request) {
    final input = jsonEncode(request).toNativeUtf8();
    Pointer<Utf8> output = nullptr;
    try {
      output = _execute(input);
      if (output == nullptr) throw MihrabCoreException('no response');
      final reply = jsonDecode(output.toDartString()) as Map<String, dynamic>;
      if (reply['ok'] != true) throw MihrabCoreException('${reply['error']}');
      return reply['data'];
    } finally {
      malloc.free(input);
      if (output != nullptr) _free(output);
    }
  }
}
