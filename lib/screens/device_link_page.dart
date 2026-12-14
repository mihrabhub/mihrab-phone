// Device linking ported verbatim from Capacitor `mihrab-phone/src/ui/local-sync-ui.js`:
// - Linked state: Saved device cards (online pill via peer.last, «زامن الآن» + «إدارة الربط», hairline + pill chips),
//   standalone «المزامنة التلقائية» card, dashed «+ ربط حاسوب آخر» button.
// - Pending state: focused «تأكيد الربط مع <name>» card with spaced 6-digit code + «تأكيد الربط» & «إلغاء».
// - «إدارة الربط» modal («الأجهزة المرتبطة»): live status, «تعديل الاتصال» (configure direction & groups + two-way
//   initial choice dialog), and «فك الربط» with confirmation dialog.
// - Pairing state: Hero QR/Photo/Text card + Sync Options card (hiding location when direction == desktop-to-phone).
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/qr_camera.dart';
import '../i18n.dart';
import '../lessons/library_service.dart';
import '../perf/mihrab_motion.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/mihrab_select.dart';
import '../widgets/svg_canvas.dart';

const _groupKeys = [
  ('channels', 'مكتبة السماع والقوائم', 'مكتبة السماع', 'Audio Library & Playlists', 'Audio'),
  ('reminders', 'التذكيرات', 'التذكيرات', 'Reminders', 'Reminders'),
  ('wird', 'الأوراد والتقدّم', 'الأوراد', 'Routines & Progress', 'Routines'),
  ('settings', 'اللغة والمظهر', 'المظهر', 'Language & Appearance', 'Appearance'),
  ('location', 'الموقع الدقيق', 'الموقع', 'Precise Location', 'Location'),
];

const _directionKeys = [
  ('phone-to-desktop', 'من الهاتف إلى الحاسوب', 'Phone to Desktop'),
  ('desktop-to-phone', 'من الحاسوب إلى الهاتف', 'Desktop to Phone'),
  ('two-way', 'مزامنة تبادلية', 'Two-way Sync'),
];

class DeviceLinkPanel extends StatefulWidget {
  const DeviceLinkPanel({super.key, required this.state});
  final AppState state;
  @override
  State<DeviceLinkPanel> createState() => _DeviceLinkPanelState();
}

class _DeviceLinkPanelState extends State<DeviceLinkPanel> {
  String _direction = 'phone-to-desktop';
  final _groups = {for (final g in _groupKeys) g.$1: true};
  String? _message;
  bool _busy = false;
  bool _showAddAnother = false;
  bool _waitingApproval = false;
  bool _manualOpen = false;
  final _code = TextEditingController();
  Timer? _poll;

  @override
  void initState() {
    super.initState();
    _run('status');
  }

  @override
  void dispose() {
    _code.dispose();
    _poll?.cancel();
    super.dispose();
  }

  Future<Map<String, dynamic>?> _run(String op, [Map<String, Object?> args = const {}]) async {
    setState(() => _busy = true);
    try {
      final out = await widget.state.syncCall(op, args);
      final error = out['error'];
      if (mounted) setState(() => _message = error is Map ? '${error['message']}' : null);
      return out;
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  List<String> get _chosen => [
        for (final e in _groups.entries)
          if (e.value && (e.key != 'location' || _direction != 'desktop-to-phone')) e.key,
      ];

  String _directionLabel(MihrabI18n i18n, Object? key) {
    for (final d in _directionKeys) {
      if (d.$1 == key) return i18n.tr(d.$2, d.$3);
    }
    return '';
  }

  Future<void> _pairRaw(String raw) async {
    final i18n = MihrabI18n.of(context);
    if (_chosen.isEmpty) {
      setState(() => _message = i18n.tr('اختر مجموعة بيانات واحدة على الأقل.', 'Select at least one data group.'));
      return;
    }
    if (!isMihrabInvite(raw)) {
      setState(() => _message = i18n.tr('استخدم رمز ربط محراب الظاهر على الحاسوب.', 'Use the Mihrab link code shown on desktop.'));
      return;
    }
    final out = await _run('pair', {'raw': raw, 'direction': _direction, 'groups': _chosen});
    if (out?['error'] == null && mounted) {
      setState(() {
        _showAddAnother = false;
        _manualOpen = false;
        _waitingApproval = false;
      });
    }
  }

  Future<void> _pairFromText() async {
    String raw;
    try {
      raw = decodeMihrabTextCode(_code.text);
    } catch (e) {
      setState(() => _message = '$e');
      return;
    }
    await _pairRaw(raw);
  }

  Future<void> _scanWithCamera() async {
    final i18n = MihrabI18n.of(context);
    if (_chosen.isEmpty) {
      setState(() => _message = i18n.tr('اختر مجموعة بيانات واحدة على الأقل.', 'Select at least one data group.'));
      return;
    }
    String? liveStatus;
    final scanned = await showQrScannerTemplateDialog(
      context,
      statusMessage: liveStatus,
      cameraPreviewBuilder: (setStatus, setBlocked) =>
          QrCameraView(onStatusChanged: setStatus, onBlockedChanged: setBlocked),
    );
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    await _pairRaw(scanned.trim());
  }

  Future<void> _pairFromPhoto() async {
    String? raw;
    try {
      raw = await widget.state.pickQrFromGallery();
    } catch (e) {
      if (mounted) setState(() => _message = '$e');
      return;
    }
    if (raw == null) return;
    await _pairRaw(raw);
  }

  void _stopApproval() {
    _poll?.cancel();
    _poll = null;
    if (mounted) setState(() => _waitingApproval = false);
  }

  void _startApprovalPolling() {
    if (_waitingApproval) return;
    setState(() => _waitingApproval = true);
    showMihrabFeedback(context, MihrabI18n.of(context).tr('بانتظار موافقة الحاسوب.', 'Waiting for desktop approval.'));
    _poll?.cancel();
    final until = DateTime.now().add(const Duration(minutes: 10));
    Future<void> pollOnce() async {
      if (!mounted || !_waitingApproval) return;
      if (DateTime.now().isAfter(until)) {
        _stopApproval();
        await _run('cancel');
        return;
      }
      final out = await widget.state.syncCall('finish');
      if (!mounted || !_waitingApproval) return;
      final value = out['value'];
      final error = out['error'];
      if (value is Map && value['waiting'] == true) {
        _poll = Timer(const Duration(milliseconds: 1400), pollOnce);
        return;
      }
      if (error is Map && error['retryable'] == true) {
        _poll = Timer(const Duration(milliseconds: 1800), pollOnce);
        return;
      }
      _stopApproval();
      final i18n = MihrabI18n.of(context);
      if (error is Map) {
        await _run('cancel');
        if (mounted) setState(() => _message = '${error['message']}');
      } else {
        await _run('status');
        if (mounted) {
          showMihrabFeedback(context, i18n.tr('تم ربط الهاتف بالحاسوب.', 'Phone linked to desktop.'));
        }
      }
    }

    _poll = Timer(Duration.zero, pollOnce);
  }

  Future<void> _openManageDialog(BuildContext context) async {
    await _run('status');
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _ManageLinkedDevicesDialog(
        state: widget.state,
        directionLabel: _directionLabel,
        onChanged: () => _run('status'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    return ListenableBuilder(
      listenable: Listenable.merge([widget.state, LibraryService.instance]),
      builder: (context, _) {
        final devMode = LibraryService.instance.devIncludeRestricted;
        final activeProto = widget.state.devSyncProtocolOverride ?? 5;
        final status = widget.state.syncStatus;
        final links = ((status?['links'] as List?) ?? const []).cast<Map>();
        final candidate = status?['candidate'];
        final candidateName = status?['candidateName'] as String?;
        final canAddMore = links.length < 4 &&
            !links.any((peer) => (peer['link'] as Map?)?['direction'] != 'phone-to-desktop');
        final availableDirs = [
          for (final d in _directionKeys)
            if (links.isEmpty || d.$1 == 'phone-to-desktop') d,
        ];
        if (!availableDirs.any((d) => d.$1 == _direction)) {
          _direction = 'phone-to-desktop';
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (devMode) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: p.accentPrimary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.accentPrimary.withValues(alpha: 0.34)),
                ),
                child: Row(
                  children: [
                    Icon(Icons.developer_mode_rounded, size: 18, color: p.accentPrimary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            i18n.tr('وضع المطور · بروتوكول الربط', 'Dev Mode · Sync Protocol'),
                            style: TextStyle(color: p.accentPrimary, fontSize: 12.2, fontWeight: FontWeight.w700),
                          ),
                          Text(
                            activeProto == 5
                                ? i18n.tr('الافتراضي للإصدار (v5)', 'Release default (v5)')
                                : i18n.tParams('devicelinkpage.TemporaryTestOverrideVActiveproto772bab8', {'activeProto': '${activeProto}'}, 'تجاوز مؤقت للاختبار (v{activeProto})', 'Temporary test override (v{activeProto})'),
                            style: TextStyle(color: p.textSecondary, fontSize: 11.2),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.remove_circle_outline_rounded, size: 20, color: p.textPrimary),
                      onPressed: activeProto > 1
                          ? () {
                              final next = activeProto - 1;
                              widget.state.setDevSyncProtocolOverride(next == 5 ? null : next);
                            }
                          : null,
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.bgPrimary.withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.borderSubtle),
                      ),
                      child: Directionality(
                        textDirection: TextDirection.ltr,
                        child: Text(
                          'v$activeProto',
                          style: TextStyle(
                            color: p.accentPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: Icon(Icons.add_circle_outline_rounded, size: 20, color: p.textPrimary),
                      onPressed: activeProto < 9
                          ? () {
                              final next = activeProto + 1;
                              widget.state.setDevSyncProtocolOverride(next == 5 ? null : next);
                            }
                          : null,
                    ),
                    if (activeProto != 5)
                      TextButton(
                        style: TextButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          minimumSize: const Size(0, 30),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: () => widget.state.setDevSyncProtocolOverride(null),
                        child: Text(i18n.tr('v5', 'v5'), style: TextStyle(color: p.accentPrimary, fontSize: 12, fontWeight: FontWeight.w700)),
                      ),
                  ],
                ),
              ),
            ],
            if (_message != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: p.accentPrimary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: p.accentPrimary.withValues(alpha: 0.30)),
                  ),
                  child: Text(
                    i18n.localize(_message!),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.accentPrimary, fontSize: 13, height: 1.5),
                  ),
                ),
              ),

            // 1. Linked desktop cards + Auto-Sync card (Image 6 — Capacitor local-sync-ui.js:487-534)
            if (links.isNotEmpty) ...[
              for (var i = 0; i < links.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                _SavedDeviceCard(
                  entry: links[i],
                  busy: _busy,
                  directionLabel: _directionLabel(i18n, (links[i]['link'] as Map?)?['direction']),
                  onSyncNow: () async {
                    final out = await _run('tick', {'desktopId': (links[i]['link'] as Map)['desktopId']});
                    if (out?['error'] == null && context.mounted) {
                      showMihrabFeedback(context, i18n.tr('تمت المزامنة.', 'Synced.'));
                    }
                  },
                  onManage: () => _openManageDialog(context),
                ),
              ],
              const SizedBox(height: 12),
              // Standalone single-row Automatic Sync card
              MihrabCardPanel(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                radius: 18,
                child: InkWell(
                  onTap: _busy ? null : () => _run('autoSync', {'enabled': status?['autoSync'] == false}),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          i18n.tr('المزامنة التلقائية', 'Automatic Sync'),
                          style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Transform.scale(
                        scale: 0.78,
                        child: Switch(
                          value: status?['autoSync'] != false,
                          onChanged: _busy ? null : (v) => _run('autoSync', {'enabled': v}),
                          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            // 2. Pending Pairing Confirmation Card (Image 5 — Capacitor local-sync-ui.js:537-559)
            if (candidate != null) ...[
              MihrabCardPanel(
                padding: const EdgeInsets.all(20),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      candidateName != null && candidateName.isNotEmpty
                          ? '${i18n.tr('تأكيد الربط مع', 'Confirm link with')} $candidateName'
                          : i18n.tr('تأكيد ربط الحاسوب', 'Confirm Desktop Link'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 14),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 14),
                        decoration: BoxDecoration(
                          color: p.bgPrimary.withValues(alpha: 0.42),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: p.borderSubtle),
                        ),
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: Text(
                            _formatCode('$candidate'),
                            style: TextStyle(
                              color: p.accentPrimary,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 4,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _waitingApproval
                          ? i18n.tr('بانتظار موافقة الحاسوب…', 'Waiting for desktop approval…')
                          : i18n.tr('طابق هذا الرمز على الحاسوب ثم وافق منه.', 'Match this code on desktop then approve it there.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textSecondary, fontSize: 13, height: 1.5),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        if (!_waitingApproval) ...[
                          Expanded(
                            child: _HeroButton(
                              primary: true,
                              height: 44,
                              label: i18n.tr('تأكيد الربط', 'Confirm Link'),
                              onTap: _busy ? null : _startApprovalPolling,
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                        Expanded(
                          child: _HeroButton(
                            height: 44,
                            label: i18n.tr('إلغاء', 'Cancel'),
                            onTap: _busy
                                ? null
                                : () async {
                                    _stopApproval();
                                    await _run('cancel');
                                  },
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ]
            // 3. "+ ربط حاسوب آخر" dashed button when already linked (Image 6 — Capacitor local-sync-ui.js:563-568)
            else if (links.isNotEmpty && canAddMore && !_showAddAnother) ...[
              _DashedAddButton(
                label: i18n.tr('ربط حاسوب آخر', 'Link another desktop'),
                onTap: () => setState(() => _showAddAnother = true),
              ),
            ]
            // 4. Pairing Setup: Hero Scan Card + Clean Sync Options Card (when unlinked or adding another)
            else if (links.isEmpty || (canAddMore && _showAddAnother)) ...[
              MihrabCardPanel(
                padding: const EdgeInsets.all(18),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: p.accentPrimary.withValues(alpha: .14),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: p.accentPrimary.withValues(alpha: .30)),
                        ),
                        alignment: Alignment.center,
                        child: MihrabSvgIcon(innerSvg: _badgeSvg, size: 26, color: p.accentPrimary, strokeWidth: 1.7),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      i18n.tr(
                        links.isEmpty ? 'اربط هاتفك بالحاسوب' : 'ربط حاسوب إضافي',
                        links.isEmpty ? 'Link Your Phone to Desktop' : 'Link Another Desktop',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 240),
                        child: Text(
                          i18n.tr('مزامنة محلية مباشرة ومشفّرة عبر نفس شبكة Wi-Fi.', 'Direct encrypted local sync over the same Wi-Fi network.'),
                          textAlign: TextAlign.center,
                          style: TextStyle(color: p.textSecondary, fontSize: 13, height: 1.55),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0xFF4FD18B).withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: const Color(0xFF4FD18B).withValues(alpha: .28)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const MihrabSvgIcon(innerSvg: _lockSvg, size: 13, color: Color(0xFF68D89B), strokeWidth: 2.1),
                            const SizedBox(width: 6),
                            Text(
                              i18n.tr('اتصال مشفّر TLS 1.3', 'TLS 1.3 Encrypted'),
                              style: const TextStyle(color: Color(0xFF68D89B), fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    _HeroButton(
                      primary: true,
                      height: 50,
                      icon: _scanSvg,
                      label: i18n.tr('مسح رمز QR', 'Scan QR Code'),
                      onTap: _busy ? null : _scanWithCamera,
                    ),
                    const SizedBox(height: 9),
                    Row(
                      children: [
                        Expanded(
                          child: _HeroButton(
                            height: 42,
                            icon: _photoSvg,
                            label: i18n.tr('من صورة', 'From Photo'),
                            onTap: _busy ? null : _pairFromPhoto,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _HeroButton(
                            height: 42,
                            icon: _textSvg,
                            label: i18n.tr('رمز نصي', 'Text Code'),
                            onTap: () => setState(() => _manualOpen = !_manualOpen),
                          ),
                        ),
                      ],
                    ),
                    if (_manualOpen) ...[
                      const SizedBox(height: 9),
                      TextField(
                        controller: _code,
                        maxLines: 3,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(isDense: true),
                      ),
                      const SizedBox(height: 8),
                      _HeroButton(
                        primary: true,
                        height: 44,
                        label: i18n.tr('متابعة بالرمز النصي', 'Continue with text code'),
                        onTap: _busy ? null : _pairFromText,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
              MihrabCardPanel(
                padding: const EdgeInsets.all(18),
                radius: 20,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      i18n.tr('خيارات المزامنة', 'Sync Options'),
                      style: TextStyle(color: p.textPrimary, fontSize: 16.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    MihrabSelect<String>(
                      value: _direction,
                      options: [
                        for (final d in availableDirs) MihrabSelectOption(value: d.$1, label: i18n.tr(d.$2, d.$3)),
                      ],
                      onChanged: (v) => setState(() {
                        _direction = v;
                        if (v == 'desktop-to-phone') _groups['location'] = false;
                      }),
                    ),
                    const SizedBox(height: 6),
                    for (final (n, g) in _groupKeys.indexed)
                      if (g.$1 != 'location' || _direction != 'desktop-to-phone') ...[
                        if (n > 0) Divider(height: 1, color: p.borderSubtle),
                        InkWell(
                          onTap: () => setState(() => _groups[g.$1] = !_groups[g.$1]!),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(i18n.tr(g.$2, g.$4), style: TextStyle(color: p.textPrimary, fontSize: 14)),
                                ),
                                Transform.scale(
                                  scale: 0.76,
                                  child: Switch(
                                    value: _groups[g.$1]!,
                                    onChanged: (v) => setState(() => _groups[g.$1] = v),
                                    materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                  ],
                ),
              ),
              if (links.isNotEmpty && _showAddAnother) ...[
                const SizedBox(height: 10),
                Align(
                  alignment: AlignmentDirectional.center,
                  child: TextButton(
                    onPressed: () => setState(() => _showAddAnother = false),
                    child: Text(i18n.tr('إغلاق إضافة حاسوب آخر', 'Close add another desktop')),
                  ),
                ),
              ],
            ],
          ],
        );
      },
    );
  }

  static String _formatCode(String raw) {
    final digits = raw.replaceAll(RegExp(r'\s+'), '');
    if (digits.length == 6) return '${digits.substring(0, 3)} ${digits.substring(3)}';
    return raw;
  }
}

// Icons copied verbatim from mihrab-phone/src/ui/local-sync-ui.js.
const _badgeSvg = '<path d="M4 7V5a1 1 0 0 1 1-1h2M17 4h2a1 1 0 0 1 1 1v2M4 17v2a1 1 0 0 0 1 1h2M17 20h2a1 1 0 0 0 1-1v-2"/><rect x="7.5" y="7.5" width="3.5" height="3.5" rx=".5"/><rect x="13" y="7.5" width="3.5" height="3.5" rx=".5"/><rect x="7.5" y="13" width="3.5" height="3.5" rx=".5"/><path d="M13 13h1.5v1.5H13zM15.5 15.5H17V17h-1.5zM13 16.5h1.5"/>';
const _lockSvg = '<rect x="5" y="11" width="14" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>';
const _scanSvg = '<path d="M4 7V5a1 1 0 0 1 1-1h2M17 4h2a1 1 0 0 1 1 1v2M4 17v2a1 1 0 0 0 1 1h2M17 20h2a1 1 0 0 0 1-1v-2"/><path d="M7 12h10"/>';
const _photoSvg = '<rect x="3" y="4" width="18" height="16" rx="2"/><circle cx="8.5" cy="9.5" r="1.5"/><path d="m21 15-5-5L5 20"/>';
const _textSvg = '<path d="M4 7V5h16v2M12 5v14m-3 0h6"/>';

String _formatLastTime(Object? rawLast, bool isArabic) {
  if (rawLast == null) return '';
  DateTime? dt;
  if (rawLast is num) {
    dt = DateTime.fromMillisecondsSinceEpoch(rawLast.toInt()).toLocal();
  } else if (rawLast is String) {
    dt = DateTime.tryParse(rawLast)?.toLocal();
  }
  if (dt == null) return '';
  final h12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final mm = dt.minute.toString().padLeft(2, '0');
  final ss = dt.second.toString().padLeft(2, '0');
  final suffix = isArabic ? (dt.hour < 12 ? 'ص' : 'م') : (dt.hour < 12 ? 'AM' : 'PM');
  return '$h12:$mm:$ss $suffix';
}

List<String> _extractShortGroupChips(Map link, MihrabI18n i18n) {
  final raw = link['groups'];
  final out = <String>[];
  if (raw is List) {
    for (final g in _groupKeys) {
      if (raw.contains(g.$1)) out.add(i18n.tr(g.$3, g.$5));
    }
  } else if (raw is Map) {
    for (final g in _groupKeys) {
      if (raw[g.$1] == true) out.add(i18n.tr(g.$3, g.$5));
    }
  }
  return out;
}

/// Saved linked device card matching Capacitor `local-sync-ui.js` (Image 6):
/// header (desktop icon + real name + live «متصل / غير متصل» pill via peer.last + direction),
/// primary «زامن الآن» + secondary «إدارة الربط», hairline divider, and «المُزامَن:» pill chips.
class _SavedDeviceCard extends StatelessWidget {
  const _SavedDeviceCard({
    required this.entry,
    required this.busy,
    required this.directionLabel,
    required this.onSyncNow,
    required this.onManage,
  });

  final Map entry;
  final bool busy;
  final String directionLabel;
  final VoidCallback onSyncNow;
  final VoidCallback onManage;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final link = (entry['link'] as Map?) ?? const {};
    // Exact Capacitor rule (local-sync-ui.js:507): online = !!peer.last && !peer.protocolMismatch
    final online = entry['last'] != null && entry['protocolMismatch'] != true;
    final statusColor = online ? const Color(0xFF4FD18B) : p.textSecondary;
    final chips = _extractShortGroupChips(link, i18n);
    final conflicts = (entry['conflicts'] as List?) ?? const [];

    return MihrabCardPanel(
      padding: const EdgeInsets.all(16),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: p.accentPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: p.accentPrimary.withValues(alpha: 0.24)),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.desktop_windows_rounded, size: 21, color: p.accentPrimary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        Text(
                          '${entry['desktopName'] ?? entry['host']}',
                          style: TextStyle(color: p.textPrimary, fontSize: 15.5, fontWeight: FontWeight.w800),
                        ),
                        _StatusPill(online: online, color: statusColor),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      [
                        if (directionLabel.isNotEmpty) directionLabel,
                        if (conflicts.isNotEmpty) i18n.tr('يوجد تعارض', 'Conflict'),
                      ].join(' · '),
                      style: TextStyle(color: p.textSecondary, fontSize: 12.6),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (entry['protocolMismatch'] == true) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: p.accentPrimary.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.accentPrimary.withValues(alpha: 0.28)),
              ),
              child: Text(
                i18n.tr('إصدار محراب على الحاسوب لا يوافق هذا الإصدار.', 'Mihrab Desktop version is incompatible with this version.'),
                style: TextStyle(color: p.accentPrimary, fontSize: 12, fontWeight: FontWeight.w600),
              ),
            ),
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _HeroButton(
                  primary: true,
                  height: 42,
                  label: i18n.tr('زامن الآن', 'Sync Now'),
                  onTap: busy ? null : onSyncNow,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _HeroButton(
                  height: 42,
                  label: i18n.tr('إدارة الربط', 'Manage Link'),
                  onTap: busy ? null : onManage,
                ),
              ),
            ],
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: p.borderSubtle),
            const SizedBox(height: 12),
            _SyncedChipsRow(chips: chips),
          ],
        ],
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({required this.online, required this.color});
  final bool online;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: online ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: online ? 0.34 : 0.22)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 5),
          Text(
            online ? i18n.tr('متصل', 'Online') : i18n.tr('غير متصل', 'Offline'),
            style: TextStyle(color: color, fontSize: 11.2, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _SyncedChipsRow extends StatelessWidget {
  const _SyncedChipsRow({required this.chips});
  final List<String> chips;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${i18n.tr('المُزامَن', 'Synced')}:',
          style: TextStyle(color: p.textSecondary, fontSize: 12.2, fontWeight: FontWeight.w600),
        ),
        for (final label in chips)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: p.bgPrimary.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: p.borderSubtle),
            ),
            child: Text(
              label,
              style: TextStyle(color: p.textPrimary.withValues(alpha: 0.88), fontSize: 11.8, fontWeight: FontWeight.w600),
            ),
          ),
      ],
    );
  }
}

class _DashedAddButton extends StatelessWidget {
  const _DashedAddButton({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: p.bgSurface.withValues(alpha: 0.55),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.borderSubtle, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_rounded, size: 19, color: p.textPrimary),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(color: p.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// «إدارة الربط» → «الأجهزة المرتبطة» modal matching Image 7 & Capacitor `local-sync-ui.js:296-453`:
/// lists connected desktops with «تعديل الاتصال» (direction + groups editor + two-way initial resolution) and «فك الربط».
class _ManageLinkedDevicesDialog extends StatefulWidget {
  const _ManageLinkedDevicesDialog({
    required this.state,
    required this.directionLabel,
    required this.onChanged,
  });

  final AppState state;
  final String Function(MihrabI18n, Object?) directionLabel;
  final Future<void> Function() onChanged;

  @override
  State<_ManageLinkedDevicesDialog> createState() => _ManageLinkedDevicesDialogState();
}

class _ManageLinkedDevicesDialogState extends State<_ManageLinkedDevicesDialog> {
  Map? _editingPeer;
  String _editDirection = 'phone-to-desktop';
  final Map<String, bool> _editGroups = {for (final g in _groupKeys) g.$1: true};
  bool _busy = false;
  String? _statusMsg;

  void _startEdit(Map peer) {
    final link = (peer['link'] as Map?) ?? const {};
    final rawGroups = (link['groups'] as List?) ?? const [];
    setState(() {
      _editingPeer = peer;
      _editDirection = '${link['direction'] ?? 'phone-to-desktop'}';
      for (final g in _groupKeys) {
        _editGroups[g.$1] = rawGroups.contains(g.$1);
      }
      if (_editDirection == 'desktop-to-phone') _editGroups['location'] = false;
      _statusMsg = null;
    });
  }

  Future<void> _saveEdit(List<Map> allLinks) async {
    final i18n = MihrabI18n.of(context);
    final peer = _editingPeer;
    if (peer == null) return;
    final chosen = [
      for (final g in _groupKeys)
        if (_editGroups[g.$1] == true && (g.$1 != 'location' || _editDirection != 'desktop-to-phone')) g.$1,
    ];
    if (chosen.isEmpty) {
      setState(() => _statusMsg = i18n.tr('اختر مجموعة بيانات واحدة على الأقل.', 'Select at least one data group.'));
      return;
    }
    setState(() {
      _busy = true;
      _statusMsg = null;
    });
    try {
      final desktopId = (peer['link'] as Map)['desktopId'];
      final out = await widget.state.syncCall('configure', {
        'desktopId': desktopId,
        'direction': _editDirection,
        'groups': chosen,
      });
      final error = out['error'];
      if (error is Map) {
        if (mounted) setState(() => _statusMsg = '${error['message']}');
        return;
      }
      await widget.onChanged();
      if (!mounted) return;
      final links = ((widget.state.syncStatus?['links'] as List?) ?? const []).cast<Map>();
      final initialPeer = links.where((item) {
        final details = (item['details'] as List?) ?? const [];
        return details.any((c) => c is Map && c['initial'] == true);
      }).firstOrNull;
      if (initialPeer != null) {
        Navigator.pop(context);
        await _showTwoWayInitialDialog(context, initialPeer);
      } else {
        setState(() => _editingPeer = null);
        showMihrabFeedback(context, i18n.tr('تم تحديث خصائص الربط.', 'Link settings updated.'));
      }
    } catch (e) {
      if (mounted) setState(() => _statusMsg = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showTwoWayInitialDialog(BuildContext context, Map peer) async {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final details = (peer['details'] as List?) ?? const [];
    final versions = [
      for (final c in details)
        if (c is Map && c['initial'] == true) c['version'],
    ];
    final peerLabel = '${peer['desktopName'] ?? i18n.tr('الحاسوب', 'Desktop')}';
    final picked = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.bgSecondary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.borderSubtle)),
        title: Text(
          i18n.tr('بداية المزامنة التبادلية', 'Start Two-Way Sync'),
          style: TextStyle(color: p.accentPrimary, fontWeight: FontWeight.w700),
        ),
        content: Text(
          i18n.tr(
            'اختر الجهاز الذي تبدأ منه النسخة الأساسية، وبعدها تتزامن التغييرات في الاتجاهين تلقائياً.',
            'Choose which device provides the initial baseline; changes will sync both ways automatically afterwards.',
          ),
          style: TextStyle(color: p.textSecondary, height: 1.55),
        ),
        actionsOverflowDirection: VerticalDirection.down,
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx, 'phone'),
            child: Text(i18n.tParams('devicelinkpage.UsePhoneDataFirstTo7ef65aa', {'peerLabel': '${peerLabel}'}, 'اعتماد بيانات الهاتف أولاً (إلى {peerLabel})', 'Use phone data first (to {peerLabel})')),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, 'desktop'),
            child: Text(i18n.tParams('devicelinkpage.UsePeerlabelDataFirstae944f0', {'peerLabel': '${peerLabel}'}, 'اعتماد بيانات {peerLabel} أولاً', 'Use {peerLabel} data first')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(i18n.t('action.cancel', 'إلغاء')),
          ),
        ],
      ),
    );
    if (picked != 'phone' && picked != 'desktop') return;
    await widget.state.syncCall('tick', {
      'desktopId': (peer['link'] as Map)['desktopId'],
      'resolution': {'versions': versions, 'side': picked},
    });
    await widget.onChanged();
    if (context.mounted) {
      showMihrabFeedback(context, i18n.tr('تم تفعيل المزامنة التبادلية بنجاح.', 'Two-way sync enabled.'));
    }
  }

  Future<void> _confirmUnlink(Map peer) async {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.bgSecondary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.borderSubtle)),
        title: Text(
          i18n.tr('تأكيد فك الربط', 'Confirm Unlink'),
          style: TextStyle(color: p.accentPrimary, fontWeight: FontWeight.w700),
        ),
        content: Text(
          i18n.tr('فك ربط هذا الجهاز؟', 'Unlink this device?'),
          style: TextStyle(color: p.textPrimary, height: 1.5),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(i18n.t('action.cancel', 'إلغاء'))),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFE06D65), foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(i18n.tr('فك الربط', 'Unlink')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.state.syncCall('unlink', {'desktopId': (peer['link'] as Map)['desktopId']});
      await widget.onChanged();
      if (mounted) {
        Navigator.pop(context);
        showMihrabFeedback(context, i18n.tr('تم فك ربط الجهاز.', 'Device unlinked.'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final isAr = i18n.language.code == 'ar';

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: MihrabModalPop(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440, maxHeight: 580),
          child: Container(
            decoration: BoxDecoration(
              color: p.bgSecondary,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.borderSubtle),
              boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 14))],
            ),
            padding: const EdgeInsets.all(18),
            child: ListenableBuilder(
              listenable: widget.state,
              builder: (context, _) {
                final links = ((widget.state.syncStatus?['links'] as List?) ?? const []).cast<Map>();
                return Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            i18n.tr('الأجهزة المرتبطة', 'Linked Devices'),
                            style: mihrabDisplayStyle(context, fontSize: 19, color: p.accentPrimary),
                          ),
                        ),
                        Material(
                          color: p.bgPrimary.withValues(alpha: p.isDark ? 0.35 : 0.25),
                          shape: StadiumBorder(side: BorderSide(color: p.borderSubtle)),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => Navigator.pop(context),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                              child: Text(
                                i18n.t('action.close', 'إغلاق'),
                                style: TextStyle(color: p.textPrimary, fontSize: 12.8, fontWeight: FontWeight.w600),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (_statusMsg != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(_statusMsg!, style: TextStyle(color: p.accentPrimary, fontSize: 12.8)),
                      ),
                    Flexible(
                      child: SingleChildScrollView(
                        child: _editingPeer != null
                            ? _buildEditView(context, p, i18n, links)
                            : links.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 20),
                                    child: Text(
                                      i18n.tr('لا توجد أجهزة مرتبطة.', 'No linked devices.'),
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: p.textSecondary),
                                    ),
                                  )
                                : Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      for (final peer in links) ...[
                                        _buildManagePeerCard(context, p, i18n, isAr, peer),
                                        const SizedBox(height: 10),
                                      ],
                                    ],
                                  ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildManagePeerCard(BuildContext context, MihrabPalette p, MihrabI18n i18n, bool isAr, Map peer) {
    final link = (peer['link'] as Map?) ?? const {};
    final online = peer['last'] != null && peer['protocolMismatch'] != true;
    final statusColor = online ? const Color(0xFF4FD18B) : p.textSecondary;
    final lastTime = _formatLastTime(peer['last'], isAr);
    final dirLabel = widget.directionLabel(i18n, link['direction']);
    final chips = _extractShortGroupChips(link, i18n);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.bgPrimary.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: p.accentPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.accentPrimary.withValues(alpha: 0.24)),
                ),
                alignment: Alignment.center,
                child: Icon(Icons.desktop_windows_rounded, size: 20, color: p.accentPrimary),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${peer['desktopName'] ?? peer['host']}',
                      style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 5),
                    _StatusPill(online: online, color: statusColor),
                    const SizedBox(height: 6),
                    Text(
                      lastTime.isNotEmpty
                          ? '$dirLabel · ${i18n.tr('آخر اتصال', 'Last contact')} $lastTime'
                          : '$dirLabel · ${i18n.tr('بانتظار اتصال', 'Waiting for connection')}',
                      style: TextStyle(color: p.textSecondary, fontSize: 12.2, height: 1.45),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _HeroButton(
                  height: 40,
                  label: i18n.tr('تعديل الاتصال', 'Edit Connection'),
                  onTap: _busy ? null : () => _startEdit(peer),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Material(
                  color: const Color(0xFFE06D65),
                  borderRadius: BorderRadius.circular(13.5),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _busy ? null : () => _confirmUnlink(peer),
                    child: SizedBox(
                      height: 40,
                      child: Center(
                        child: Text(
                          i18n.tr('فك الربط', 'Unlink'),
                          style: const TextStyle(color: Colors.white, fontSize: 13.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: p.borderSubtle),
            const SizedBox(height: 12),
            _SyncedChipsRow(chips: chips),
          ],
        ],
      ),
    );
  }

  Widget _buildEditView(BuildContext context, MihrabPalette p, MihrabI18n i18n, List<Map> allLinks) {
    final peer = _editingPeer!;
    final dirs = [
      for (final d in _directionKeys)
        if (allLinks.length <= 1 || d.$1 == 'phone-to-desktop') d,
    ];
    if (!dirs.any((d) => d.$1 == _editDirection)) _editDirection = 'phone-to-desktop';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '${i18n.tr('تعديل اتصال', 'Edit connection')} ${peer['desktopName'] ?? peer['host']}',
          style: TextStyle(color: p.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 10),
        MihrabSelect<String>(
          value: _editDirection,
          options: [for (final d in dirs) MihrabSelectOption(value: d.$1, label: i18n.tr(d.$2, d.$3))],
          onChanged: (v) => setState(() {
            _editDirection = v;
            if (v == 'desktop-to-phone') _editGroups['location'] = false;
          }),
        ),
        const SizedBox(height: 10),
        for (final g in _groupKeys)
          if (g.$1 != 'location' || _editDirection != 'desktop-to-phone')
            InkWell(
              onTap: () => setState(() => _editGroups[g.$1] = !(_editGroups[g.$1] ?? false)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(i18n.tr(g.$2, g.$4), style: TextStyle(color: p.textPrimary, fontSize: 13.8)),
                    ),
                    Transform.scale(
                      scale: 0.76,
                      child: Switch(
                        value: _editGroups[g.$1] == true,
                        onChanged: (v) => setState(() => _editGroups[g.$1] = v),
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _HeroButton(
                primary: true,
                height: 42,
                label: i18n.tr('حفظ خصائص الربط', 'Save Settings'),
                onTap: _busy ? null : () => _saveEdit(allLinks),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _HeroButton(
                height: 42,
                label: i18n.tr('رجوع', 'Back'),
                onTap: _busy ? null : () => setState(() => _editingPeer = null),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// .btn-primary / .btn-secondary inside the hero card, with an optional leading icon.
class _HeroButton extends StatelessWidget {
  const _HeroButton({required this.label, required this.height, required this.onTap, this.icon, this.primary = false});
  final String label;
  final String? icon;
  final double height;
  final bool primary;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final fg = primary ? p.onAccent : p.textPrimary;
    return Opacity(
      opacity: onTap == null ? .55 : 1,
      child: Material(
        color: primary ? p.accentPrimary : p.bgPrimary.withValues(alpha: p.isDark ? 0.45 : 0.65),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(primary ? 14 : 13),
          side: primary ? BorderSide.none : BorderSide(color: p.borderSubtle),
        ),
        elevation: primary ? 4 : 0,
        shadowColor: p.accentPrimary.withValues(alpha: .26),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  MihrabSvgIcon(innerSvg: icon!, size: primary ? 21 : 16, color: fg, strokeWidth: primary ? 1.9 : 1.8),
                  SizedBox(width: primary ? 10 : 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: fg, fontSize: primary ? 14.5 : 13.5, fontWeight: primary ? FontWeight.w700 : FontWeight.w600),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Camera QR Scanner modal matching Capacitor `#sync-camera-dialog` (Image 3):
/// clean dark modal, circular close button, upright live camera feed, 4 glowing corner brackets + sweep line,
/// and a single clean bottom status pill.
Future<String?> showQrScannerTemplateDialog(
  BuildContext context, {
  Widget? cameraPreview,
  Widget Function(ValueChanged<String> setStatus, ValueChanged<bool> setBlocked)? cameraPreviewBuilder,
  String? statusMessage,
}) {
  return showDialog<String>(
    context: context,
    barrierDismissible: true,
    builder: (_) => _QrScannerModal(
      cameraPreview: cameraPreview,
      cameraPreviewBuilder: cameraPreviewBuilder,
      statusMessage: statusMessage,
    ),
  );
}

class _QrScannerModal extends StatefulWidget {
  const _QrScannerModal({this.cameraPreview, this.cameraPreviewBuilder, this.statusMessage});
  final Widget? cameraPreview;
  final Widget Function(ValueChanged<String> setStatus, ValueChanged<bool> setBlocked)? cameraPreviewBuilder;
  final String? statusMessage;

  @override
  State<_QrScannerModal> createState() => _QrScannerModalState();
}

class _QrScannerModalState extends State<_QrScannerModal> with SingleTickerProviderStateMixin {
  late final AnimationController _beam;
  String? _liveStatus;
  /// The camera cannot run: hide the scan frame, sweep line and status pill.
  bool _blocked = false;

  @override
  void initState() {
    super.initState();
    _liveStatus = widget.statusMessage;
    _beam = AnimationController(vsync: this, duration: const Duration(milliseconds: 2100));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final eco = MihrabPerfConfig.of(context).isEco;
    if (eco) {
      _beam.stop();
    } else if (!_beam.isAnimating) {
      _beam.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _beam.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final eco = MihrabPerfConfig.of(context).isEco;

    final preview = widget.cameraPreviewBuilder != null
        ? widget.cameraPreviewBuilder!((msg) {
            if (mounted) setState(() => _liveStatus = msg);
          }, (blocked) {
            if (mounted && blocked != _blocked) setState(() => _blocked = blocked);
          })
        : widget.cameraPreview;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: MihrabModalPop(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Container(
            decoration: BoxDecoration(
              color: p.bgSecondary,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.borderStrong),
              boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 30, offset: Offset(0, 14))],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 14, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          i18n.t('sync.scanCode', i18n.tr('مسح رمز ربط محراب', 'Scan Mihrab Link QR')),
                          style: TextStyle(color: p.textPrimary, fontSize: 17, fontWeight: FontWeight.w700),
                        ),
                      ),
                      Material(
                        color: p.bgPrimary.withValues(alpha: 0.45),
                        shape: CircleBorder(side: BorderSide(color: p.borderSubtle)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.pop(context),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Center(
                              child: MihrabSvgIcon(innerSvg: MihrabIcons.close, size: 15, color: p.textPrimary),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                AspectRatio(
                  aspectRatio: 0.78,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      preview ?? const ColoredBox(color: Colors.black),
                      // Reticle overlay
                      if (!_blocked) Center(
                        child: SizedBox(
                          width: 230,
                          height: 230,
                          child: Stack(
                            children: [
                              CustomPaint(
                                size: const Size(230, 230),
                                painter: _ReticleBracketsPainter(color: p.accentPrimary),
                              ),
                              if (!eco)
                                AnimatedBuilder(
                                  animation: _beam,
                                  builder: (_, _) => Positioned(
                                    left: 16,
                                    right: 16,
                                    top: 18 + _beam.value * 190,
                                    child: Container(
                                      height: 2.5,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          colors: [Colors.transparent, p.accentPrimary, Colors.transparent],
                                        ),
                                        boxShadow: [
                                          BoxShadow(color: p.accentPrimary.withValues(alpha: 0.6), blurRadius: 10),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      // Single clean bottom status pill
                      if (!_blocked) Positioned(
                        left: 14,
                        right: 14,
                        bottom: 14,
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.72),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
                          ),
                          child: Text(
                            _liveStatus ??
                                i18n.tr('وجّه الكاميرا نحو رمز QR على شاشة الحاسوب', 'Point the camera at the QR code on desktop'),
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ReticleBracketsPainter extends CustomPainter {
  const _ReticleBracketsPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    const len = 34.0;
    const r = 14.0;
    final w = size.width;
    final h = size.height;

    // Top-left
    canvas.drawPath(
      Path()
        ..moveTo(0, len)
        ..lineTo(0, r)
        ..quadraticBezierTo(0, 0, r, 0)
        ..lineTo(len, 0),
      paint,
    );
    // Top-right
    canvas.drawPath(
      Path()
        ..moveTo(w - len, 0)
        ..lineTo(w - r, 0)
        ..quadraticBezierTo(w, 0, w, r)
        ..lineTo(w, len),
      paint,
    );
    // Bottom-left
    canvas.drawPath(
      Path()
        ..moveTo(0, h - len)
        ..lineTo(0, h - r)
        ..quadraticBezierTo(0, h, r, h)
        ..lineTo(len, h),
      paint,
    );
    // Bottom-right
    canvas.drawPath(
      Path()
        ..moveTo(w - len, h)
        ..lineTo(w - r, h)
        ..quadraticBezierTo(w, h, w, h - r)
        ..lineTo(w, h - len),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _ReticleBracketsPainter old) => old.color != color;
}
