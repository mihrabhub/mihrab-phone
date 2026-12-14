// Cryptographic Developer Attestation Client (TLS + RFC 8032 Ed25519 Challenge-Response).
// - On Desktop (Windows): connects to local loopback Guardian (127.0.0.1:47822) to self-attest
//   using the local DPAPI-sealed private key (no phone needed).
// - On Phone (Android): discovers the developer PC over local LAN (UDP probe on 47821 + optional
//   saved host), opens an encrypted TLS channel on 47822, sends a fresh 32-byte CSPRNG nonce,
//   and verifies the PC's Ed25519 signature inside Rust `dev_auth_verify` against the compiled-in
//   public key (`EMBEDDED_DEV_PUBLIC_KEY_HEX`).
// - NEVER accepts unauthenticated toggles; private key NEVER leaves the PC.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../core/mihrab_core.dart';

class DevAuthResult {
  const DevAuthResult({
    required this.verified,
    required this.reason,
    this.host,
    this.lease,
  });

  final bool verified;
  final String reason;
  final String? host;
  final Map<String, dynamic>? lease;
}

class DevAuthClient {
  static const int discoveryPort = 47821;
  static const int attestPort = 47822;
  static const String _whoisProbe = 'MIHRAB_DEV_WHOIS_V1';

  static String _randomNonceHex() {
    final rng = Random.secure();
    final sb = StringBuffer();
    for (var i = 0; i < 32; i++) {
      sb.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return sb.toString();
  }

  /// Checks whether a previously stored signed developer lease is still cryptographically valid.
  static bool verifyStoredLease(Map<String, dynamic>? lease, String deviceId) {
    if (lease == null || lease.isEmpty) return false;
    try {
      final res = MihrabCore.instance.call({
        'action': 'dev_auth_verify_lease',
        'deviceId': deviceId,
        'issuedMs': lease['issuedMs'],
        'expiresMs': lease['expiresMs'],
        'signatureHex': lease['signatureHex'],
        'nowMs': DateTime.now().millisecondsSinceEpoch,
      }) as Map;
      return res['verified'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Runs a full cryptographic challenge-response attestation against the developer PC.
  static Future<DevAuthResult> authenticate({
    required String deviceId,
    String? preferredHost,
  }) async {
    final info = MihrabCore.instance.call({'action': 'dev_auth_info'}) as Map;
    if (info['provisioned'] != true) {
      return const DevAuthResult(verified: false, reason: 'not_provisioned');
    }
    final expectedFp = (info['fingerprint'] as String?) ?? '';

    // 1. Resolve candidate host(s): loopback on Windows PC; LAN discovery + saved host on Phone.
    final candidates = <String>[];
    if (Platform.isWindows) {
      candidates.add('127.0.0.1');
    } else {
      if (preferredHost != null && preferredHost.trim().isNotEmpty) {
        candidates.add(preferredHost.trim());
      }
      final discovered = await _discoverLanHost(expectedFp);
      if (discovered != null && !candidates.contains(discovered)) {
        candidates.insert(0, discovered);
      }
    }

    if (candidates.isEmpty) {
      return const DevAuthResult(verified: false, reason: 'pc_unreachable');
    }

    // 2. Attempt TLS challenge-response against each candidate host.
    var lastReason = 'pc_unreachable';
    for (final host in candidates) {
      final res = await _challengeHost(
        host: host,
        deviceId: deviceId,
        expectedFingerprint: expectedFp,
      );
      if (res.verified) return res;
      lastReason = res.reason;
    }
    return DevAuthResult(verified: false, reason: lastReason);
  }

  /// Sends a single LAN UDP discovery packet looking for the developer's Guardian daemon.
  static Future<String?> _discoverLanHost(String expectedFingerprint) async {
    RawDatagramSocket? sock;
    try {
      sock = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      sock.broadcastEnabled = true;
      final completer = Completer<String?>();
      final sub = sock.listen((ev) {
        if (ev != RawSocketEvent.read || completer.isCompleted) return;
        final dg = sock!.receive();
        if (dg == null) return;
        try {
          final msg = jsonDecode(utf8.decode(dg.data)) as Map;
          if (msg['service'] == 'mihrab-dev-guardian') {
            final fp = '${msg['fingerprint'] ?? ''}';
            if (expectedFingerprint.isEmpty || fp.toLowerCase() == expectedFingerprint.toLowerCase()) {
              completer.complete(dg.address.address);
            }
          }
        } catch (_) {}
      });

      final payload = utf8.encode(_whoisProbe);
      // Broadcast to 255.255.255.255 and subnet broadcast addresses of active IPv4 interfaces
      try {
        sock.send(payload, InternetAddress('255.255.255.255'), discoveryPort);
      } catch (_) {}
      try {
        final ifaces = await NetworkInterface.list(type: InternetAddressType.IPv4);
        for (final iface in ifaces) {
          for (final addr in iface.addresses) {
            final parts = addr.address.split('.');
            if (parts.length == 4) {
              final bcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
              try {
                sock.send(payload, InternetAddress(bcast), discoveryPort);
              } catch (_) {}
            }
          }
        }
      } catch (_) {}

      final found = await completer.future.timeout(
        const Duration(milliseconds: 1400),
        onTimeout: () => null,
      );
      await sub.cancel();
      return found;
    } catch (_) {
      return null;
    } finally {
      sock?.close();
    }
  }

  /// Opens a TLS-encrypted TCP connection to the Guardian on [host]:47822, sends a fresh 32-byte
  /// CSPRNG challenge, and cryptographically verifies the returned Ed25519 signature in Rust.
  static Future<DevAuthResult> _challengeHost({
    required String host,
    required String deviceId,
    required String expectedFingerprint,
  }) async {
    SecureSocket? socket;
    try {
      // Transport encryption via TLS (local self-signed cert); peer identity is strictly
      // authenticated at the cryptographic layer by Ed25519 against EMBEDDED_DEV_PUBLIC_KEY!
      socket = await SecureSocket.connect(
        host,
        attestPort,
        timeout: const Duration(seconds: 3),
        onBadCertificate: (_) => true,
      );

      final nonceHex = _randomNonceHex();
      final tsMs = DateTime.now().millisecondsSinceEpoch;
      final reqLine = '${jsonEncode({
            'action': 'attest',
            'nonceHex': nonceHex,
            'timestampMs': tsMs,
            'deviceId': deviceId,
          })}\n';
      socket.add(utf8.encode(reqLine));
      await socket.flush();

      final line = await utf8.decoder
          .bind(socket)
          .transform(const LineSplitter())
          .first
          .timeout(const Duration(seconds: 4));

      final reply = jsonDecode(line) as Map<String, dynamic>;
      if (reply['ok'] != true) {
        return DevAuthResult(verified: false, reason: '${reply['error'] ?? 'rejected'}', host: host);
      }

      // Rust cryptographic Ed25519 verification against the compiled-in public key!
      final verify = MihrabCore.instance.call({
        'action': 'dev_auth_verify',
        'nonceHex': nonceHex,
        'timestampMs': tsMs,
        'nowMs': DateTime.now().millisecondsSinceEpoch,
        'deviceId': deviceId,
        'keyFingerprint': reply['keyFingerprint'] ?? expectedFingerprint,
        'signatureHex': reply['signatureHex'] ?? '',
      }) as Map;

      if (verify['verified'] == true) {
        final rawLease = reply['lease'];
        return DevAuthResult(
          verified: true,
          reason: 'ok',
          host: host,
          lease: rawLease is Map ? Map<String, dynamic>.from(rawLease) : null,
        );
      }
      return DevAuthResult(
        verified: false,
        reason: '${verify['reason'] ?? 'signature_invalid'}',
        host: host,
      );
    } on TimeoutException {
      return DevAuthResult(verified: false, reason: 'pc_unreachable', host: host);
    } on SocketException {
      return DevAuthResult(verified: false, reason: 'pc_unreachable', host: host);
    } catch (_) {
      return DevAuthResult(verified: false, reason: 'attest_error', host: host);
    } finally {
      try {
        await socket?.close();
      } catch (_) {}
    }
  }
}
