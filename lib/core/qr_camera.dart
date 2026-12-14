// Live camera scanning of the pairing code (Capacitor: local-sync-ui.js camera dialog + jsQR). Android's Camera2
// (MihrabQrCamera.kt) draws the preview into a Flutter SurfaceTexture (which already applies Android's upright
// display transform matrix) and keeps the latest greyscale frame for Rust QR decoding.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';
import 'mihrab_core.dart';

/// local-sync-ui.js isInvite: the JSON the desktop puts in its QR code.
bool isMihrabInvite(String raw) {
  try {
    final v = jsonDecode(raw);
    return v is Map &&
        v['version'] == 1 &&
        v['port'] == 17777 &&
        RegExp(r'^[A-Za-z0-9_-]{43}$').hasMatch('${v['invitation'] ?? ''}') &&
        RegExp(r'^[a-f0-9]{64}$').hasMatch('${v['pin'] ?? ''}');
  } catch (_) {
    return false;
  }
}

/// local-sync-ui.js decodeInvite: «mihrab1.» + base64url of the invite JSON. Throws the Arabic message.
String decodeMihrabTextCode(String code) {
  final value = code.replaceAll(RegExp(r'[\s\u061c\u200e\u200f\u202a-\u202e\u2066-\u2069]+', unicode: true), '');
  if (!RegExp(r'^mihrab1\.[A-Za-z0-9_-]{1,700}$').hasMatch(value)) throw 'رمز الربط النصي غير صالح.';
  try {
    return utf8.decode(base64Url.decode(base64Url.normalize(value.substring(8))));
  } catch (_) {
    throw 'رمز الربط النصي غير صالح.';
  }
}

class QrCameraView extends StatefulWidget {
  const QrCameraView({super.key, this.onStatusChanged, this.onBlockedChanged});
  final ValueChanged<String>? onStatusChanged;
  /// True while the camera cannot run (permission refused or camera error): the modal hides its scan frame.
  final ValueChanged<bool>? onBlockedChanged;

  @override
  State<QrCameraView> createState() => _QrCameraViewState();
}

class _QrCameraViewState extends State<QrCameraView> {
  static const _channel = MethodChannel('mihrab/platform');
  int? _texture;
  double _sensorW = 1280;
  double _sensorH = 720;
  int _sensorRotation = 90;
  Timer? _timer;
  bool _reading = false;
  bool _done = false;
  String? _error;
  /// denied (ask again) | blocked (Android stopped asking: settings) | null.
  String? _permission;
  AppLifecycleListener? _lifecycle;
  bool _openedSettings = false;

  void _say(String text, {bool isError = false}) {
    widget.onStatusChanged?.call(text);
    if (mounted && isError) setState(() => _error = text);
  }

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_openedSettings) {
        _openedSettings = false;
        _start();
      }
    });
    _start();
  }

  Future<void> _start() async {
    Map<Object?, Object?>? out;
    try {
      out = await _channel.invokeMethod<Map<Object?, Object?>>('qrCameraStart');
    } catch (_) {
      out = {'error': 'camera'};
    }
    if (!mounted) {
      _channel.invokeMethod('qrCameraStop');
      return;
    }
    final error = out?['error'];
    if (out == null || error != null) {
      widget.onBlockedChanged?.call(true);
      setState(() {
        _permission = error == 'blocked' || error == 'denied' ? '$error' : null;
        _error = _permission != null ? 'permission' : 'camera';
      });
      return;
    }
    widget.onBlockedChanged?.call(false);
    _permission = null;
    final w = (out['width'] as num).toDouble();
    final h = (out['height'] as num).toDouble();
    final rotation = (out['rotation'] as num?)?.toInt() ?? 90;
    setState(() {
      _texture = (out!['textureId'] as num).toInt();
      _sensorW = w;
      _sensorH = h;
      _sensorRotation = rotation;
      _error = null;
    });
    _timer = Timer.periodic(const Duration(milliseconds: 250), (_) => _read());
  }

  Future<void> _read() async {
    if (_reading || _done) return;
    _reading = true;
    try {
      final frame = await _channel.invokeMethod<Map<Object?, Object?>>('qrCameraFrame');
      if (frame == null || !mounted) return;
      final text = MihrabCore.instance.decodeQr(
        frame['bytes'] as Uint8List,
        (frame['width'] as num).toInt(),
        (frame['height'] as num).toInt(),
      );
      if (text == null || !mounted) return;
      if (!isMihrabInvite(text.trim())) {
        _say('هذا الرمز غير مخصص لربط محراب.');
        return;
      }
      _done = true;
      _timer?.cancel();
      Navigator.of(context).pop(text.trim());
    } catch (_) {
      // A dropped frame: the next tick tries again.
    } finally {
      _reading = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle?.dispose();
    _channel.invokeMethod('qrCameraStop');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = _texture;
    final isPortrait = MediaQuery.orientationOf(context) == Orientation.portrait;
    // Android SurfaceTexture already rotates Camera2 preview frames upright via getTransformMatrix();
    // we only size the texture box to the natural upright aspect ratio so it fills cleanly without distortion.
    final uprightAspect = (isPortrait && (_sensorRotation == 90 || _sensorRotation == 270))
        ? (_sensorH / _sensorW)
        : (_sensorW / _sensorH);

    return Stack(
      fit: StackFit.expand,
      children: [
        if (id != null)
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: 1000 * uprightAspect,
              height: 1000,
              child: Texture(textureId: id),
            ),
          )
        else if (_error != null)
          _CameraUnavailable(
            permission: _permission,
            onAllow: _start,
            onSettings: () {
              _openedSettings = true;
              _channel.invokeMethod('openSettings', {'kind': 'app'}).catchError((_) {});
            },
          ),
      ],
    );
  }
}

/// Shown instead of the scan frame: what failed, in one line, and one button (ask again, then settings).
class _CameraUnavailable extends StatelessWidget {
  const _CameraUnavailable({required this.permission, required this.onAllow, required this.onSettings});
  final String? permission;
  final VoidCallback onAllow;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final blocked = permission == 'blocked';
    return ColoredBox(
      color: p.bgSecondary,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.no_photography_rounded, size: 44, color: p.accentPrimary),
              const SizedBox(height: 14),
              Text(
                i18n.tr('تعذّر مسح الرمز', "Can't scan the code"),
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              Text(
                permission == null
                    ? i18n.tr('تعذّر تشغيل الكاميرا.', 'The camera could not start.')
                    : blocked
                        ? i18n.tr('فعّل الكاميرا من الإعدادات.', 'Turn on the camera in settings.')
                        : i18n.tr('لم يُمنح إذن الكاميرا.', 'Camera permission was not granted.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textSecondary, fontSize: 13.5, height: 1.5),
              ),
              if (permission != null) ...[
                const SizedBox(height: 18),
                MihrabPrimaryButton(
                  label: blocked ? i18n.tr('فتح الإعدادات', 'Open settings') : i18n.tr('السماح بالكاميرا', 'Allow camera'),
                  height: 44,
                  onPressed: blocked ? onSettings : onAllow,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
