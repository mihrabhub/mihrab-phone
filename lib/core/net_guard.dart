// Network guard for the features that use a lot of data: recitations, audio lessons and Nabra through an outside
// host. On an unmetered network they run without a question. On a metered one (Android's flag; Data Saver or an
// unknown network count as metered) the user confirms each feature once per metered session, unless they chose
// never to be asked. Small service files (prices, offsets, calendar, catalogs) never go through here.
//
// A metered session counts the app's traffic while it is on a metered network. It ends (status 'expired') after
// a full minute on an unmetered network, or after 24 hours without metered use; the next metered use starts a new
// session from zero. Every 500 MB used in the running session shows a notice, unless the user turned it off.
// When the user blocked the app's network, none of this applies: a window says so, with a button that turns the
// network back on and one that opens the network settings.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

// material_ui, not flutter/material: the app has no Material localizations, so Flutter's own showDialog and
// AlertDialog failed with a null check (MaterialLocalizations.of) and no question was ever shown.
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../i18n.dart';
import '../widgets/mihrab_alert_dialog.dart';
import '../lessons/library_service.dart';
import 'app_state.dart';
import 'diag_log.dart';
import '../theme.dart';

enum NetFeature { recitation, lessons, nabra, books, hadith }

const _channel = MethodChannel('mihrab/platform');
const usageStepBytes = 500 * 1024 * 1024;
const unmeteredToEnd = Duration(minutes: 1);
const idleToEnd = Duration(hours: 24);

/// The metered sessions and the user's choices; pure, so it can be tested without a device.
class NetSessions {
  NetSessions([Map<String, dynamic>? raw])
      : sessions = [for (final s in (raw?['sessions'] as List? ?? const [])) Map<String, dynamic>.from(s as Map)],
        never = Map<String, bool>.from(raw?['never'] as Map? ?? const {}),
        confirmed = Map<String, int>.from(raw?['confirmed'] as Map? ?? const {});

  final List<Map<String, dynamic>> sessions;
  final Map<String, bool> never;
  final Map<String, int> confirmed;
  DateTime? _unmeteredSince;

  Map<String, dynamic>? get active => sessions.where((s) => s['status'] == 'active').lastOrNull;

  void _expire(Map<String, dynamic> s, DateTime at) {
    s['status'] = 'expired';
    s['ended'] = at.millisecondsSinceEpoch;
  }

  /// One reading of the network. [delta] is the app's traffic since the previous reading. Returns true when the
  /// running session has just passed another 500 MB.
  bool step(DateTime now, {required bool connected, required bool metered, required int delta}) {
    final ms = now.millisecondsSinceEpoch;
    var s = active;
    if (s != null && ms - (s['last'] as int) > idleToEnd.inMilliseconds) {
      _expire(s, now);
      s = null;
    }
    if (!connected) return false;
    if (!metered) {
      _unmeteredSince ??= now;
      if (s != null && now.difference(_unmeteredSince!) >= unmeteredToEnd) _expire(s, now);
      return false;
    }
    _unmeteredSince = null;
    if (s == null) {
      s = {'id': ms, 'start': ms, 'last': ms, 'bytes': 0, 'warned': 0, 'status': 'active'};
      sessions.add(s);
      if (sessions.length > 30) sessions.removeRange(0, sessions.length - 30);
    }
    s['bytes'] = (s['bytes'] as int) + delta;
    s['last'] = ms;
    final steps = (s['bytes'] as int) ~/ usageStepBytes;
    if (steps > (s['warned'] as int)) {
      s['warned'] = steps;
      return true;
    }
    return false;
  }

  /// Whether [feature] still needs the user's confirmation in the running session.
  bool needsConfirm(NetFeature feature) {
    final s = active;
    if (s == null || never[feature.name] == true) return false;
    return confirmed[feature.name] != s['id'];
  }

  void confirm(NetFeature feature, {bool forever = false}) {
    final s = active;
    if (s != null) confirmed[feature.name] = s['id'] as int;
    if (forever) never[feature.name] = true;
  }

  Map<String, dynamic> toJson() => {'version': 1, 'sessions': sessions, 'never': never, 'confirmed': confirmed};
}

/// A size as one isolated run (number and unit together), so it reads correctly inside text of either direction.
String formatSize(MihrabI18n i18n, int bytes) {
  final (value, unit) = bytes >= 1024 * 1024 * 1024
      ? (bytes / (1024 * 1024 * 1024), i18n.tr('غيغابايت', 'GB'))
      : bytes >= 1024 * 1024
          ? (bytes / (1024 * 1024), i18n.tr('ميغابايت', 'MB'))
          : (bytes / 1024, i18n.tr('كيلوبايت', 'KB'));
  final number = value.toStringAsFixed(value >= 10 ? 0 : 1).replaceFirst(RegExp(r'\.0$'), '');
  final open = String.fromCharCode(i18n.isRtl ? 0x2067 : 0x2066), close = String.fromCharCode(0x2069);
  return '$open$number $unit$close';
}

/// The colours of the page a question belongs to (the book's paper, the mushaf's paper, Nabra's navy editor),
/// so the window looks part of that page rather than of the app's theme.
class NetDialogStyle {
  const NetDialogStyle({required this.surface, required this.ink, required this.muted, required this.accent, required this.onAccent, required this.border, required this.dark});
  final Color surface, ink, muted, accent, onAccent, border;
  final bool dark;

  factory NetDialogStyle.of(MihrabPalette p) => NetDialogStyle(
      surface: p.bgSurfaceElevated, ink: p.textPrimary, muted: p.textSecondary, accent: p.accentPrimary, onAccent: p.onAccent, border: p.borderStrong, dark: p.isDark);
}

class NetGuard {
  NetGuard._();

  final _styles = <NetFeature, NetDialogStyle>{};

  /// A page sets the colours for its feature's questions while it is open, and clears them (null) when it closes.
  void useStyle(NetFeature feature, NetDialogStyle? style) => style == null ? _styles.remove(feature) : _styles[feature] = style;

  NetDialogStyle _styleFor(NetFeature? feature, BuildContext ctx) => (feature == null ? null : _styles[feature]) ?? NetDialogStyle.of(MihrabPalette.of(ctx));
  static final instance = NetGuard._();

  GlobalKey<NavigatorState>? _navigator;
  AppState? _state;
  VoidCallback? _openNetworkSettings;
  NetSessions _data = NetSessions();
  bool _loaded = false;
  int? _lastBytes;
  Timer? _timer;
  bool _ticking = false;
  bool _warning = false;
  bool? _lastMetered;

  /// Called once by the app shell.
  void attach({required GlobalKey<NavigatorState> navigator, required AppState state, required VoidCallback openNetworkSettings}) {
    _navigator = navigator;
    _state = state;
    _openNetworkSettings = openNetworkSettings;
    _timer ??= Timer.periodic(const Duration(seconds: 15), (_) => tick());
    tick();
  }

  Future<File> _file() async {
    final dir = await _channel.invokeMethod<String>('filesDir');
    return File('$dir${Platform.pathSeparator}metered-sessions.json');
  }

  Future<void> _load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (await f.exists()) _data = NetSessions((jsonDecode(await f.readAsString()) as Map).cast<String, dynamic>());
    } catch (_) {}
  }

  Future<void> _save() async {
    try {
      await (await _file()).writeAsString(jsonEncode(_data.toJson()));
    } catch (_) {}
  }

  /// Reads the network and the app's traffic; returns whether the network is metered.
  Future<bool> tick() async {
    if (!Platform.isAndroid) return false;
    if (_ticking) return _data.active != null;
    _ticking = true;
    try {
      await _load();
      final status = await _channel.invokeMapMethod<String, dynamic>('netStatus') ?? const {};
      final total = (await _channel.invokeMethod<num>('trafficBytes'))?.toInt() ?? 0;
      final delta = _lastBytes == null ? 0 : (total - _lastBytes!).clamp(0, 1 << 40);
      _lastBytes = total;
      final metered = status['metered'] == true;
      final before = jsonEncode(_data.toJson());
      final warn = _data.step(DateTime.now(), connected: status['connected'] == true, metered: metered, delta: delta);
      if (jsonEncode(_data.toJson()) != before) await _save();
      if (warn && _data.never['usage'] != true) unawaited(_showUsageNotice());
      if (metered != _lastMetered) {
        _lastMetered = metered;
        DiagLog.instance.add('net', 'network: connected=${status['connected']} metered=$metered session=${_data.active?['id']}');
      }
      return metered;
    } catch (e) {
      DiagLog.instance.add('net', 'tick failed (counted as unmetered): $e');
      return false;
    } finally {
      _ticking = false;
    }
  }

  // A context inside the navigator (its overlay). The navigator's own context has no navigator above it, so
  // showDialog (which looks for the root navigator above the context) failed with a null check: no question was
  // ever shown and the download went on.
  BuildContext? get _context => _navigator?.currentState?.overlay?.context;

  /// Whether the user blocked the network this feature needs.
  bool blocked(NetFeature feature) => _blocked(feature);

  /// True only on a connected, unmetered network that the user did not block: for downloads nobody asked for yet.
  Future<bool> freeToPrefetch(NetFeature feature) async {
    if (_blocked(feature)) return false;
    final status = await _channel.invokeMapMethod<String, dynamic>('netStatus') ?? const {};
    return status['connected'] == true && status['metered'] != true;
  }

  bool _blocked(NetFeature feature) {
    final sw = _state?.networkSwitches ?? const {};
    final category = feature == NetFeature.lessons ? 'audio' : 'other';
    return sw['allowInternet'] == false || sw[category] == false;
  }

  /// Asks before [feature] uses the network: the blocked window, then the metered confirmation. [bytes] is shown
  /// when the size is known. With [askOnMetered] false only the blocked window applies (small files).
  Future<bool> allow(NetFeature feature, {int? bytes, bool askOnMetered = true}) async {
    final log = DiagLog.instance;
    final tag = '${feature.name} bytes=${bytes ?? '?'}';
    if (_blocked(feature)) {
      log.add('net', '$tag: blocked by the user, window shown');
      if (!await _showBlocked(feature)) return false;
    }
    if (!askOnMetered) {
      log.add('net', '$tag: small, no question');
      return true;
    }
    if (!await tick()) {
      log.add('net', '$tag: unmetered, no question');
      return true;
    }
    if (!_data.needsConfirm(feature)) {
      final why = _data.never[feature.name] == true ? 'never ask (user chose)' : 'already confirmed in this session ${_data.active?['id']}';
      log.add('net', '$tag: metered, no question: $why');
      return true;
    }
    final ctx = _context;
    if (ctx == null) {
      log.add('net', '$tag: metered, but no navigator to ask');
      return true;
    }
    log.add('net', '$tag: metered, asking');
    final ({bool ok, bool forever})? answer;
    try {
      answer = await showDialog<({bool ok, bool forever})>(
        context: ctx,
        barrierDismissible: false,
        builder: (_) => _MeteredConfirmDialog(feature: feature, bytes: bytes, style: _styleFor(feature, ctx)),
      );
    } catch (e) {
      // Without an answer nothing is downloaded on the data plan.
      log.add('net', '$tag: the question failed: $e');
      return false;
    }
    log.add('net', '$tag: answer ok=${answer?.ok} forever=${answer?.forever}');
    if (answer == null || !answer.ok) return false;
    _data.confirm(feature, forever: answer.forever);
    await _save();
    return true;
  }

  Future<bool> _showBlocked(NetFeature feature) async {
    final ctx = _context;
    final state = _state;
    if (ctx == null || state == null) return false;
    final choice = await showDialog<String>(context: ctx, builder: (_) => const _BlockedDialog());
    if (choice == 'enable') {
      await state.setNetworkSwitch('allowInternet', true);
      await state.setNetworkSwitch(feature == NetFeature.lessons ? 'audio' : 'other', true);
      if (feature == NetFeature.lessons) LibraryService.instance.updateNetworkPolicy(true);
      return true;
    }
    if (choice == 'settings') {
      _navigator?.currentState?.popUntil((r) => r.isFirst);
      _openNetworkSettings?.call();
    }
    return false;
  }

  /// Developer mode: shows the 500 MB notice as it appears, without changing any saved choice.
  Future<void> previewUsageNotice(BuildContext context) async {
    DiagLog.instance.add('net', 'usage notice preview pressed');
    try {
      final ctx = _context ?? context;
      await showDialog<bool>(context: ctx, builder: (_) => _UsageDialog(bytes: usageStepBytes, style: _styleFor(null, ctx)));
    } catch (e) {
      DiagLog.instance.add('net', 'usage notice preview failed: $e');
    }
  }

  /// Developer mode: forgets the "already confirmed" and "never ask" answers, so the questions show again.
  Future<void> resetAnswers() async {
    await _load();
    _data.confirmed.clear();
    _data.never.clear();
    await _save();
    DiagLog.instance.add('net', 'answers reset');
  }

  Future<void> _showUsageNotice() async {
    final ctx = _context;
    final s = _data.active;
    if (ctx == null || s == null || _warning) return;
    _warning = true;
    try {
      final forever = await showDialog<bool>(context: ctx, builder: (_) => _UsageDialog(bytes: s['bytes'] as int, style: _styleFor(null, ctx)));
      if (forever == true) {
        _data.never['usage'] = true;
        await _save();
      }
    } finally {
      _warning = false;
    }
  }
}

String _featureName(MihrabI18n i18n, NetFeature f) => switch (f) {
      NetFeature.recitation => i18n.tr('تنزيل التلاوات', 'Downloading recitations'),
      NetFeature.lessons => i18n.tr('الاستماع إلى الدروس الصوتية', 'Listening to audio lessons'),
      NetFeature.nabra => i18n.tr('مراسلة نبرة عبر مضيف خارجي', 'Messaging Nabra through an outside host'),
      NetFeature.books => i18n.tr('تحميل الكتب الكبيرة', 'Downloading large books'),
      NetFeature.hadith => i18n.tr('جلب أحاديث جديدة من موسوعة الأحاديث', 'Fetching new hadiths from HadeethEnc'),
    };

/// The frame shared by the two data plan windows: a warning badge, a title, the body, a "don't ask again" box
/// and the buttons, in the page's colours.
class _PlanDialog extends StatelessWidget {
  const _PlanDialog({
    required this.style,
    required this.icon,
    required this.title,
    required this.body,
    required this.forever,
    required this.onForever,
    required this.actions,
  });
  final NetDialogStyle style;
  final IconData icon;
  final String title;
  final List<Widget> body;
  final bool forever;
  final ValueChanged<bool> onForever;
  final List<Widget> actions;

  Color get warn => _warn(style);

  @override
  Widget build(BuildContext context) {
    final s = style;
    final i18n = MihrabI18n.of(context);
    return MihrabAlertFrame(
      style: s,
      tone: MihrabAlertTone.warning,
      icon: icon,
      title: title,
      body: body,
      footer: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => onForever(!forever),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            SizedBox(
              width: 22,
              height: 22,
              child: Checkbox(
                value: forever,
                onChanged: (v) => onForever(v ?? false),
                activeColor: s.accent,
                checkColor: s.onAccent,
                side: BorderSide(color: s.muted, width: 1.6),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(i18n.tr('لا تسألني عن هذا مجددًا', "Don't ask me about this again"), style: TextStyle(color: s.muted, fontSize: 13.5))),
          ]),
        ),
      ),
      actions: actions,
    );
  }
}

Color _warn(NetDialogStyle s) => mihrabAlertColor(s, MihrabAlertTone.warning);
Widget _primary(NetDialogStyle s, String label, VoidCallback onTap) => mihrabAlertPrimary(s, label, onTap);
Widget _secondary(NetDialogStyle s, String label, VoidCallback onTap) => mihrabAlertSecondary(s, label, onTap);

/// Before a download on a data plan: says plainly that the internet of the data plan is about to be used, for what,
/// and how much; nothing is downloaded until «use my data plan».
class _MeteredConfirmDialog extends StatefulWidget {
  const _MeteredConfirmDialog({required this.feature, this.bytes, required this.style});
  final NetFeature feature;
  final int? bytes;
  final NetDialogStyle style;
  @override
  State<_MeteredConfirmDialog> createState() => _MeteredConfirmDialogState();
}

class _MeteredConfirmDialogState extends State<_MeteredConfirmDialog> {
  bool _forever = false;
  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final s = widget.style;
    final bytes = widget.bytes;
    final dialog = _PlanDialog(
      style: s,
      icon: Icons.signal_cellular_alt_rounded,
      title: i18n.tr('هل نستخدم باقة الإنترنت؟', 'Use your mobile data?'),
      forever: _forever,
      onForever: (v) => setState(() => _forever = v),
      body: [
        Text(
          i18n.tf('أنت متصل بباقة محدودة، و{feature} سيستهلك منها.', 'You are on a metered data plan, and {feature} will use it.', {'feature': i18n.isRtl ? _featureName(i18n, widget.feature) : _featureName(i18n, widget.feature).toLowerCase()}),
          style: TextStyle(color: s.ink, fontSize: 14.5, height: 1.6),
        ),
        if (bytes != null && bytes > 0) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: _warn(s).withValues(alpha: .10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              Expanded(child: Text(i18n.tr('سيُخصم من باقتك نحو', 'About this much of your plan'), style: TextStyle(color: s.muted, fontSize: 13))),
              Text(formatSize(i18n, bytes), style: TextStyle(color: s.ink, fontSize: 18, fontWeight: FontWeight.w800)),
            ]),
          ),
        ],
        const SizedBox(height: 10),
        Text(
          i18n.tr('إن وافقت، لن نسألك عن ذلك مجددًا حتى تتصل بشبكة غير محدودة.', 'If you agree, we will not ask again until you are on an unmetered network.'),
          style: TextStyle(color: s.muted, fontSize: 12.5, height: 1.5),
        ),
      ],
      actions: [
        _secondary(s, i18n.tr('ليس الآن', 'Not now'), () => Navigator.pop(context)),
        _primary(s, i18n.tr('استخدم الباقة', 'Use my data'), () => Navigator.pop(context, (ok: true, forever: _forever))),
      ],
    );
    return dialog;
  }
}

/// Every 500 MB used on the data plan in one session.
class _UsageDialog extends StatefulWidget {
  const _UsageDialog({required this.bytes, required this.style});
  final int bytes;
  final NetDialogStyle style;
  @override
  State<_UsageDialog> createState() => _UsageDialogState();
}

class _UsageDialogState extends State<_UsageDialog> {
  bool _forever = false;
  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final s = widget.style;
    return _PlanDialog(
      style: s,
      icon: Icons.data_usage_rounded,
      title: i18n.tr('تنبيه: باقتك تُستهلك', 'Heads up: your data plan is being used'),
      forever: _forever,
      onForever: (v) => setState(() => _forever = v),
      body: [
        Center(
          child: Text(formatSize(i18n, widget.bytes), style: TextStyle(color: s.ink, fontSize: 34, fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 4),
        Text(
          i18n.tr('استهلكها محراب من باقتك المحدودة منذ أن اتصلتَ بها. تابع استهلاكك إن كانت باقتك صغيرة.',
              'Mihrab has used this much of your metered plan since you connected. Keep an eye on it if your plan is small.'),
          textAlign: TextAlign.center,
          style: TextStyle(color: s.muted, fontSize: 13.5, height: 1.6),
        ),
        const SizedBox(height: 8),
      ],
      actions: [_primary(s, i18n.tr('فهمت', 'Got it'), () => Navigator.pop(context, _forever))],
    );
  }
}

class _BlockedDialog extends StatelessWidget {
  const _BlockedDialog();
  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final s = NetDialogStyle.of(MihrabPalette.of(context));
    return MihrabAlertFrame(
      style: s,
      tone: MihrabAlertTone.warning,
      icon: Icons.wifi_off_rounded,
      title: i18n.tr('الاتصال ممنوع', 'Connection blocked'),
      body: [
        Text(i18n.tr('لقد منعتَ التطبيق من الاتصال بالإنترنت، وهذه الميزة تحتاج إليه.', 'You blocked the app from using the internet, and this feature needs it.'),
            style: TextStyle(color: s.ink, fontSize: 14.5, height: 1.6)),
      ],
      actions: [
        _secondary(s, i18n.tr('فتح إعدادات الشبكة', 'Open network settings'), () => Navigator.pop(context, 'settings')),
        _primary(s, i18n.tr('تفعيل الشبكة', 'Turn on network'), () => Navigator.pop(context, 'enable')),
      ],
    );
  }
}

@visibleForTesting
Widget buildMeteredDialogForTest(NetFeature feature, int? bytes, NetDialogStyle style) =>
    _MeteredConfirmDialog(feature: feature, bytes: bytes, style: style);

@visibleForTesting
Widget buildUsageDialogForTest(int bytes, NetDialogStyle style) => _UsageDialog(bytes: bytes, style: style);
