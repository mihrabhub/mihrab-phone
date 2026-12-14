// Metered sessions: start, count, 500 MB notices, the one-minute unmetered rule, the 24-hour idle rule and the
// per-session confirmations.
import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/net_guard.dart';

const mb = 1024 * 1024;

void main() {
  final t0 = DateTime(2026, 12, 12, 10);

  test('a session starts on metered data and warns at every 500 MB', () {
    final n = NetSessions();
    expect(n.step(t0, connected: true, metered: true, delta: 0), isFalse);
    expect(n.active, isNotNull);
    expect(n.step(t0.add(const Duration(seconds: 15)), connected: true, metered: true, delta: 499 * mb), isFalse);
    expect(n.step(t0.add(const Duration(seconds: 30)), connected: true, metered: true, delta: 2 * mb), isTrue);
    expect(n.step(t0.add(const Duration(seconds: 45)), connected: true, metered: true, delta: 100 * mb), isFalse);
    expect(n.step(t0.add(const Duration(seconds: 60)), connected: true, metered: true, delta: 400 * mb), isTrue);
  });

  test('a short pass on wifi keeps the session; a full minute ends it', () {
    final n = NetSessions();
    n.step(t0, connected: true, metered: true, delta: 300 * mb);
    final id = n.active!['id'];
    n.step(t0.add(const Duration(seconds: 10)), connected: true, metered: false, delta: 0);
    n.step(t0.add(const Duration(seconds: 50)), connected: true, metered: false, delta: 0);
    n.step(t0.add(const Duration(seconds: 55)), connected: true, metered: true, delta: 0);
    expect(n.active!['id'], id);
    n.step(t0.add(const Duration(seconds: 70)), connected: true, metered: false, delta: 0);
    n.step(t0.add(const Duration(seconds: 131)), connected: true, metered: false, delta: 0);
    expect(n.active, isNull);
    expect(n.sessions.single['status'], 'expired');
    n.step(t0.add(const Duration(minutes: 5)), connected: true, metered: true, delta: 300 * mb);
    expect(n.active!['bytes'], 300 * mb, reason: 'old sessions are not added to the new one');
    expect(n.sessions.length, 2);
  });

  test('24 hours without metered use end the session', () {
    final n = NetSessions();
    n.step(t0, connected: true, metered: true, delta: 0);
    n.step(t0.add(const Duration(hours: 25)), connected: false, metered: false, delta: 0);
    expect(n.active, isNull);
  });

  test('each feature is confirmed once per session, or never again', () {
    final n = NetSessions();
    n.step(t0, connected: true, metered: true, delta: 0);
    expect(n.needsConfirm(NetFeature.recitation), isTrue);
    n.confirm(NetFeature.recitation);
    expect(n.needsConfirm(NetFeature.recitation), isFalse);
    expect(n.needsConfirm(NetFeature.lessons), isTrue);
    n.confirm(NetFeature.lessons, forever: true);
    n.step(t0.add(const Duration(seconds: 10)), connected: true, metered: false, delta: 0);
    n.step(t0.add(const Duration(seconds: 80)), connected: true, metered: false, delta: 0);
    n.step(t0.add(const Duration(minutes: 3)), connected: true, metered: true, delta: 0);
    expect(n.needsConfirm(NetFeature.recitation), isTrue, reason: 'a new session asks again');
    expect(n.needsConfirm(NetFeature.lessons), isFalse);
    final back = NetSessions(n.toJson());
    expect(back.needsConfirm(NetFeature.lessons), isFalse);
  });
}
