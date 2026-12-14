// Bug Report & Feedback sub-page, with the categories of `mihrab-phone/src/ui/report-taxonomy.js`.
// Complete visual form with a clean typed submission callback.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/net_guard.dart' show NetDialogStyle;
import '../i18n.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import '../widgets/mihrab_alert_dialog.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/mihrab_select.dart';
import '../widgets/svg_canvas.dart';

class BugReportPayload {
  const BugReportPayload({
    required this.type,
    required this.section,
    required this.details,
    required this.note,
    required this.attachSystemInfo,
    required this.platform,
    this.shareLocation = false,
  });

  final String type; // 'Bug' | 'Content' | 'Enhancement'
  final String section;
  final String details;
  final String note;
  final bool attachSystemInfo;
  final String platform; // 'google_forms' | 'github'
  /// The user agreed, on the consent screen, to attach their location encrypted (Google Forms only).
  final bool shareLocation;
}

/// Sections whose context includes the location (country, city, time zone) or the zakat country and currency.
const reportLocationSections = {
  'prayer-calculation', 'notifications-adhan', 'location-region', 'hijri-calendar', 'qibla',
  'zakat-calculation', 'zakat-money-log', 'zakat-rulings',
};

class BugReportPanel extends StatefulWidget {
  const BugReportPanel({
    super.key,
    this.onSubmit,
    this.reports,
    this.onForget,
    this.onRequestDeletion,
  });

  /// Returns true when the report page opened, so the panel goes back to the report log.
  final Future<bool> Function(BugReportPayload payload)? onSubmit;
  /// The reports prepared on this phone, newest first (AppState.sentReports).
  final List<Map<String, Object?>> Function()? reports;
  /// Removes a report from this phone's log, by its `key`.
  final Future<void> Function(String key)? onForget;
  /// Opens a mail draft asking us to delete the Google Forms report with this ID.
  final Future<bool> Function(String id, String subject, String body)? onRequestDeletion;

  @override
  State<BugReportPanel> createState() => _BugReportPanelState();
}

class _BugReportPanelState extends State<BugReportPanel> {
  String _type = 'Bug';
  String _section = 'prayer-calculation';
  final TextEditingController _details = TextEditingController();
  final TextEditingController _note = TextEditingController();
  bool _attachSystemInfo = true;
  String _platform = 'google_forms';
  /// false: the report log; true: the new report form.
  bool _composing = false;
  /// The report open in the details view, if any.
  Map<String, Object?>? _open;

  @override
  void dispose() {
    _details.dispose();
    _note.dispose();
    super.dispose();
  }

  List<MihrabSelectOption<String>> _sectionsFor(String type, MihrabI18n i18n) {
    return switch (type) {
      'Content' => [
          MihrabSelectOption(value: 'quran-text-tajweed', label: i18n.tr('النص القرآني والتجويد', 'Quran Text & Tajweed')),
          MihrabSelectOption(value: 'quran-translation', label: i18n.tr('ترجمة معاني القرآن', 'Quran Translation')),
          MihrabSelectOption(value: 'hadith-content', label: i18n.tr('محتوى الأحاديث وشروحها', 'Hadith Content')),
          MihrabSelectOption(value: 'adhkar-content', label: i18n.tr('محتوى الأذكار', 'Adhkar Content')),
          MihrabSelectOption(value: 'ui-translation', label: i18n.tr('ترجمة الواجهة', 'UI Translation')),
          MihrabSelectOption(value: 'lessons-library-content', label: i18n.tr('بيانات مكتبة الدروس (العلماء والسلاسل والعناوين)', 'Lessons Library Data (Scholars, Series, Titles)')),
          MihrabSelectOption(value: 'zakat-rulings', label: i18n.tr('أحكام الزكاة ومصادرها', 'Zakat Rulings & Sources')),
          MihrabSelectOption(value: 'countries-currencies', label: i18n.tr('أسماء البلدان والعملات', 'Country & Currency Names')),
          MihrabSelectOption(value: 'sources-credits', label: i18n.tr('المصادر والحقوق', 'Sources & Credits')),
          MihrabSelectOption(value: 'other-content', label: i18n.tr('محتوى آخر', 'Other Content')),
        ],
      'Enhancement' => [
          MihrabSelectOption(value: 'new-feature', label: i18n.tr('ميزة جديدة', 'New Feature')),
          MihrabSelectOption(value: 'feature-improvement', label: i18n.tr('تحسين ميزة حالية', 'Feature Improvement')),
          MihrabSelectOption(value: 'ui-ux-simplification', label: i18n.tr('تبسيط التصميم والواجهة', 'UI/UX Simplification')),
        ],
      _ => [
          MihrabSelectOption(value: 'prayer-calculation', label: i18n.tr('حساب مواقيت الصلاة', 'Prayer Times Calculation')),
          MihrabSelectOption(value: 'notifications-adhan', label: i18n.tr('الإشعارات والأذان', 'Notifications & Adhan')),
          MihrabSelectOption(value: 'location-region', label: i18n.tr('الموقع والمنطقة', 'Location & Region')),
          MihrabSelectOption(value: 'mushaf-wird-layout', label: i18n.tr('المصحف وتخطيط الورد', 'Mushaf & Wird Layout')),
          MihrabSelectOption(value: 'wird-progress', label: i18n.tr('تقدم الورد', 'Wird Progress')),
          MihrabSelectOption(value: 'hifz-plan', label: i18n.tr('خطة الحفظ والمراجعة', 'Memorization Plan & Review')),
          MihrabSelectOption(value: 'hadith-fetch', label: i18n.tr('الأحاديث والمكتبة', 'Hadith & Library')),
          MihrabSelectOption(value: 'adhkar-counter', label: i18n.tr('الأذكار والعداد', 'Adhkar & Counter')),
          MihrabSelectOption(value: 'lessons-playback', label: i18n.tr('تشغيل الدروس الصوتية', 'Audio Lesson Playback')),
          MihrabSelectOption(value: 'lessons-downloads', label: i18n.tr('تحميل الدروس والاستماع دون اتصال', 'Lesson Downloads & Offline Listening')),
          MihrabSelectOption(value: 'lessons-playlists', label: i18n.tr('قوائم التشغيل والمفضلة والعلامات', 'Playlists, Favorites & Bookmarks')),
          MihrabSelectOption(value: 'lessons-library-loading', label: i18n.tr('تحميل مكتبة الدروس وتحديثها', 'Lessons Library Loading & Updates')),
          MihrabSelectOption(value: 'zakat-calculation', label: i18n.tr('حساب الزكاة', 'Zakat Calculation')),
          MihrabSelectOption(value: 'zakat-money-log', label: i18n.tr('سجل المال والحول وتذكير الزكاة', 'Money Log, Hawl & Zakat Reminder')),
          MihrabSelectOption(value: 'hijri-calendar', label: i18n.tr('التاريخ الهجري والتقويم', 'Hijri Date & Calendar')),
          MihrabSelectOption(value: 'qibla', label: i18n.tr('القبلة والبوصلة', 'Qibla & Compass')),
          MihrabSelectOption(value: 'local-sync', label: i18n.tr('ربط الأجهزة والمزامنة', 'Device Link & Sync')),
          MihrabSelectOption(value: 'storage-performance', label: i18n.tr('التخزين والأداء', 'Storage & Performance')),
          MihrabSelectOption(value: 'appearance-accessibility', label: i18n.tr('المظهر وإمكانية الوصول', 'Appearance & Accessibility')),
          MihrabSelectOption(value: 'other-technical', label: i18n.tr('خلل تقني آخر', 'Other Technical Issue')),
        ],
    };
  }

  /// What to write, for the chosen section.
  String _detailsHint(MihrabI18n i18n) => switch (_section) {
        'prayer-calculation' => i18n.tr('ما طريقة الحساب والصلاة؟ ما الوقت المعروض والوقت المتوقع؟', 'Which method and prayer? What time is shown, and what did you expect?'),
        'notifications-adhan' => i18n.tr('أي صلاة أو تنبيه؟ هل لم يصل، أم تأخر، أم وصل بلا صوت؟', 'Which prayer or reminder? Did it not arrive, arrive late, or arrive without sound?'),
        'location-region' => i18n.tr('هل الموقع المعروض خطأ؟ هل تحديده تلقائي أم يدوي؟', 'Is the location shown wrong? Is it automatic or manual?'),
        'mushaf-wird-layout' => i18n.tr('ما الرواية والصفحة؟ ما الذي يظهر خطأ في العرض؟', 'Which riwaya and page? What looks wrong on screen?'),
        'wird-progress' || 'hifz-plan' => i18n.tr('ما ورد اليوم المعروض وما المتوقع؟ ما الذي ضغطت عليه قبل ذلك؟', "What is today's portion shown, and what did you expect? What did you tap before?"),
        'hadith-fetch' => i18n.tr('هل المشكلة في عرض الحديث أم في البحث أم في تنزيل الموسوعة؟', 'Is it showing the hadith, searching, or downloading the library?'),
        'adhkar-counter' => i18n.tr('أي ذكر أو قسم؟ ما الذي حدث؟', 'Which dhikr or section? What happened?'),
        'lessons-playback' => i18n.tr('أي درس وأي سلسلة؟ هل توقف الصوت أو تقطع أو لم يبدأ؟', 'Which lesson and series? Did the audio stop, stutter or not start?'),
        'lessons-downloads' => i18n.tr('أي درس؟ هل فشل التحميل أم لا يعمل الدرس المحمّل دون اتصال؟', 'Which lesson? Did the download fail, or does the downloaded lesson not play offline?'),
        'lessons-playlists' => i18n.tr('ما القائمة أو العلامة؟ ما الذي اختفى أو لم يُحفظ؟', 'Which playlist or bookmark? What disappeared or was not saved?'),
        'lessons-library-loading' => i18n.tr('هل المكتبة فارغة أم بطيئة أم لا تتحدث؟ هل أنت متصل بالإنترنت؟', 'Is the library empty, slow, or not updating? Are you online?'),
        'zakat-calculation' => i18n.tr('ما المبالغ التي أدخلتها؟ ما الزكاة المعروضة والمتوقعة؟', 'Which amounts did you enter? What zakat is shown, and what did you expect?'),
        'zakat-money-log' => i18n.tr('ما الرصيد المسجل والتواريخ؟ ما يوم الزكاة المعروض والمتوقع؟', 'Which balances and dates are recorded? What zakat day is shown, and what did you expect?'),
        'hijri-calendar' => i18n.tr('ما التاريخ الهجري المعروض وما الصحيح في بلدك؟', 'Which Hijri date is shown, and what is correct in your country?'),
        'qibla' => i18n.tr('كم الفرق عن القبلة الصحيحة تقريبًا؟', 'Roughly how far off is the direction?'),
        'local-sync' => i18n.tr('ما الجهازان؟ في أي خطوة توقف الربط؟', 'Which two devices? At which step did linking stop?'),
        'storage-performance' => i18n.tr('أي صفحة بطيئة أو تستهلك المساحة؟ متى بدأ ذلك؟', 'Which page is slow or uses storage? When did it start?'),
        'appearance-accessibility' => i18n.tr('أي صفحة وأي عنصر؟ ما الذي يظهر خطأ؟', 'Which page and element? What looks wrong?'),
        'quran-text-tajweed' || 'quran-translation' => i18n.tr('ما السورة والآية والرواية؟ ما الخطأ وما الصحيح؟', 'Which surah, verse and riwaya? What is wrong, and what is correct?'),
        'hadith-content' => i18n.tr('ما أول الحديث؟ ما الخطأ في النص أو التخريج أو الشرح؟', 'How does the hadith begin? What is wrong in the text, grading or explanation?'),
        'adhkar-content' => i18n.tr('أي ذكر؟ ما الخطأ وما الصحيح؟', 'Which dhikr? What is wrong, and what is correct?'),
        'ui-translation' => i18n.tr('ما اللغة والعبارة؟ وما الترجمة الأصح؟', 'Which language and phrase? What is the better translation?'),
        'lessons-library-content' => i18n.tr('أي عالم أو سلسلة أو درس؟ ما الخطأ في الاسم أو العنوان؟', 'Which scholar, series or lesson? What is wrong in the name or title?'),
        'zakat-rulings' => i18n.tr('أي حكم أو مسألة؟ ما المصدر الذي تستند إليه؟', 'Which ruling or case? Which source do you rely on?'),
        'countries-currencies' => i18n.tr('أي بلد أو عملة؟ ما الاسم الصحيح؟', 'Which country or currency? What is the correct name?'),
        'new-feature' => i18n.tr('ما الميزة؟ ما الحاجة التي تحلّها لك؟', 'What feature? What need would it meet for you?'),
        'feature-improvement' || 'ui-ux-simplification' => i18n.tr('أي ميزة أو صفحة؟ ما الذي تقترح تغييره ولماذا؟', 'Which feature or page? What would you change, and why?'),
        _ => i18n.tr('صف الصفحة والخطوات، وما توقعته وما حدث بدلًا منه.', 'Describe the screen, the steps, what you expected and what happened instead.'),
      };

  String _noLocationHint(MihrabI18n i18n) =>
      i18n.tr('لا تكتب مدينتك أو بلدك في النص: يُرسل دون تشفير.', 'Do not write your city or country in the text: it is sent unencrypted.');

  void _clearDraft() {
    setState(() {
      _type = 'Bug';
      _section = 'prayer-calculation';
      _details.clear();
      _note.clear();
      _attachSystemInfo = true;
    });
  }

  Future<void> _submit() async {
    final i18n = MihrabI18n.of(context);
    if (_details.text.trim().isEmpty) {
      showMihrabFeedback(
        context,
        i18n.tr('اكتب تفاصيل البلاغ أولاً قبل المتابعة.', 'Please enter report details before continuing.'),
      );
      return;
    }
    var shareLocation = false;
    if (_platform == 'google_forms' && _attachSystemInfo && reportLocationSections.contains(_section)) {
      final answer = await showDialog<bool>(context: context, builder: (_) => const _LocationConsentDialog());
      if (answer == null || !mounted) return;
      shareLocation = answer;
    }
    final payload = BugReportPayload(
      type: _type,
      section: _section,
      details: _details.text.trim(),
      note: _note.text.trim(),
      attachSystemInfo: _attachSystemInfo,
      platform: _platform,
      shareLocation: shareLocation,
    );
    if (widget.onSubmit != null) {
      final opened = await widget.onSubmit!(payload);
      if (opened && mounted) {
        _clearDraft();
        setState(() => _composing = false);
      }
    } else {
      showMihrabFeedback(
        context,
        _platform == 'github'
            ? i18n.tr('تم تجهيز مسودة البلاغ لـ GitHub.', 'Prepared bug report draft for GitHub.')
            : i18n.tr('تم تجهيز مسودة البلاغ لاستمارة Google Forms.', 'Prepared bug report draft for Google Forms.'),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_open case final r?) {
      return _ReportDetails(
        report: r,
        sectionLabel: _sectionLabel(r['section'], MihrabI18n.of(context)),
        typeLabel: _typeLabel(r['type'], MihrabI18n.of(context)),
        onBack: () => setState(() => _open = null),
        onRequestDeletion: widget.onRequestDeletion,
        onForget: () async {
          await widget.onForget?.call('${r['key']}');
          if (mounted) setState(() => _open = null);
        },
      );
    }
    if (!_composing) {
      final i18n = MihrabI18n.of(context);
      return _ReportLog(
        reports: widget.reports?.call() ?? const [],
        sectionLabel: (v) => _sectionLabel(v, i18n),
        typeLabel: (v) => _typeLabel(v, i18n),
        onNew: () => setState(() => _composing = true),
        onOpen: (r) => setState(() => _open = r),
      );
    }
    return _buildForm(context);
  }

  String _typeLabel(Object? type, MihrabI18n i18n) => switch (type) {
        'Content' => i18n.tr('خطأ في المحتوى', 'Content Issue'),
        'Enhancement' => i18n.tr('اقتراح تحسين', 'Feature Suggestion'),
        _ => i18n.tr('خلل تقني', 'Technical Bug'),
      };

  String _sectionLabel(Object? section, MihrabI18n i18n) {
    for (final t in const ['Bug', 'Content', 'Enhancement']) {
      for (final o in _sectionsFor(t, i18n)) {
        if (o.value == section) return o.label;
      }
    }
    return '${section ?? ''}';
  }

  Widget _buildForm(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    final typeOptions = [
      MihrabSelectOption(value: 'Bug', label: i18n.tr('خلل تقني', 'Technical Bug')),
      MihrabSelectOption(value: 'Content', label: i18n.tr('خطأ في المحتوى', 'Content Issue')),
      MihrabSelectOption(value: 'Enhancement', label: i18n.tr('اقتراح تحسين', 'Feature Suggestion')),
    ];
    final sectionOptions = _sectionsFor(_type, i18n);
    if (!sectionOptions.any((s) => s.value == _section)) {
      _section = sectionOptions.first.value;
    }

    return MihrabCardPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BackTitle(
            title: i18n.tr('بلاغ جديد', 'New report'),
            onBack: () => setState(() => _composing = false),
          ),
          const SizedBox(height: 12),
          Divider(height: 1, color: p.borderSubtle),
          const SizedBox(height: 14),

          // Type selector
          _FieldLabel(i18n.tr('نوع البلاغ', 'Report Type')),
          const SizedBox(height: 6),
          MihrabSelect<String>(
            value: _type,
            options: typeOptions,
            onChanged: (v) {
              setState(() {
                _type = v;
                _section = _sectionsFor(v, i18n).first.value;
              });
            },
          ),
          const SizedBox(height: 14),

          // Section selector
          _FieldLabel(i18n.tr('القسم المعني', 'Affected Section')),
          const SizedBox(height: 6),
          MihrabSelect<String>(
            value: _section,
            options: sectionOptions,
            onChanged: (v) => setState(() => _section = v),
          ),
          const SizedBox(height: 14),

          // Details field
          _FieldLabel(i18n.tr('تفاصيل البلاغ', 'Report Details')),
          const SizedBox(height: 6),
          TextField(
            controller: _details,
            minLines: 4,
            maxLines: 6,
            style: TextStyle(color: p.textPrimary, fontSize: 13.5, height: 1.5),
            decoration: InputDecoration(
              hintText: _detailsHint(i18n),
              hintStyle: TextStyle(color: p.textSecondary.withValues(alpha: 0.72), fontSize: 13),
            ),
          ),
          const SizedBox(height: 6),
          Text(_noLocationHint(i18n), style: TextStyle(color: p.textSecondary, fontSize: 12, height: 1.4)),
          const SizedBox(height: 14),

          // Additional optional note (up to 300 chars)
          _FieldLabel(i18n.tr('ملاحظة إضافية (اختيارية)', 'Additional Note (Optional)')),
          const SizedBox(height: 6),
          TextField(
            controller: _note,
            minLines: 2,
            maxLines: 3,
            maxLength: 300,
            buildCounter: (_, {required currentLength, required isFocused, required maxLength}) => Align(
              alignment: AlignmentDirectional.centerEnd,
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Text(
                    '$currentLength/${maxLength ?? 300}',
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 12,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
            style: TextStyle(color: p.textPrimary, fontSize: 13.5),
            decoration: InputDecoration(
              hintText: i18n.tr('متى يحدث ذلك؟ هل يتكرر دائمًا أم أحيانًا؟', 'When does it happen? Every time or only sometimes?'),
              hintStyle: TextStyle(color: p.textSecondary.withValues(alpha: 0.72), fontSize: 13),
            ),
          ),
          const SizedBox(height: 10),

          // Attach system info toggle
          Row(
            children: [
              Expanded(
                child: Text(
                  i18n.tr('إرفاق معلومات التطبيق والجهاز', 'Attach app and device info'),
                  style: TextStyle(color: p.textPrimary, fontSize: 13, height: 1.45),
                ),
              ),
              const SizedBox(width: 8),
              Transform.scale(
                scale: 0.76,
                child: Switch(
                  value: _attachSystemInfo,
                  onChanged: (v) => setState(() => _attachSystemInfo = v),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Submission platform group (`منصة الإرسال`) matching 06f-settings-report.jpg
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.bgSecondary.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.borderSubtle),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  i18n.tr('منصة الإرسال', 'Submission Platform'),
                  style: TextStyle(color: p.textSecondary, fontSize: 12.5, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _PlatformOptionButton(
                        label: 'GitHub',
                        selected: _platform == 'github',
                        leading: MihrabSvgIcon(
                          innerSvg: MihrabIcons.github,
                          size: 18,
                          color: _platform == 'github' ? p.accentPrimary : p.textPrimary,
                        ),
                        onTap: () => setState(() => _platform = 'github'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _PlatformOptionButton(
                        label: 'Google Forms',
                        selected: _platform == 'google_forms',
                        leading: _GoogleGMark(size: 17),
                        onTap: () => setState(() => _platform = 'google_forms'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            _platform == 'github'
                ? i18n.tr('عام: يراه الجميع، ولا يُرفق به موقعك.', 'Public: everyone can see it; your location is never attached.')
                : i18n.tr('خاص: لا يراه إلا فريق محراب.', 'Private: only the Mihrab team sees it.'),
            style: TextStyle(color: p.textSecondary, fontSize: 12, height: 1.5),
          ),
          const SizedBox(height: 14),

          // Primary + Clear Draft buttons
          Row(
            children: [
              Expanded(
                flex: 3,
                child: MihrabPrimaryButton(
                  label: i18n.tr('تجهيز البلاغ والمتابعة', 'Prepare & Continue'),
                  height: 42,
                  radius: 14,
                  onPressed: _submit,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: MihrabSecondaryButton(
                  label: i18n.tr('مسح المسودة', 'Clear Draft'),
                  height: 42,
                  radius: 14,
                  onPressed: _clearDraft,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Asks before the location leaves the device. Both buttons stay locked for a few seconds so the text is read first.
class _LocationConsentDialog extends StatefulWidget {
  const _LocationConsentDialog();

  @override
  State<_LocationConsentDialog> createState() => _LocationConsentDialogState();
}

class _LocationConsentDialogState extends State<_LocationConsentDialog> {
  static const _wait = 6;
  int _left = _wait;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) t.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final st = NetDialogStyle.of(MihrabPalette.of(context));
    final ready = _left <= 0;
    final wait = ready ? '' : ' ($_left)';
    final c = mihrabAlertColor(st, MihrabAlertTone.sensitive);
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(padding: const EdgeInsets.only(top: 2), child: Icon(icon, size: 18, color: c)),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: TextStyle(color: st.ink, fontSize: 13.5, height: 1.5))),
          ]),
        );
    return MihrabAlertFrame(
      style: st,
      tone: MihrabAlertTone.sensitive,
      icon: Icons.lock_outline_rounded,
      title: i18n.tr('سيغادر موقعك جهازك', 'Your location will leave your device'),
      body: [
        Text(
          i18n.tr('هذا القسم يتأثر بموقعك. هل نرفقه بالبلاغ ليساعدنا على إصلاح المشكلة؟',
              'This section depends on your location. Attach it to the report to help us fix the problem?'),
          style: TextStyle(color: st.ink, fontSize: 14.5, height: 1.6),
        ),
        const SizedBox(height: 12),
        MihrabAlertBox(
          style: st,
          tone: MihrabAlertTone.sensitive,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            point(Icons.place_outlined, i18n.tr('البلد والمدينة والمنطقة الزمنية وطريقة الحساب فقط، دون إحداثيات.', 'Only country, city, time zone and calculation method, no coordinates.')),
            point(Icons.lock_outline_rounded, i18n.tr('مشفّرة قبل أن تغادر جهازك، لا يقرؤها إلا فريق محراب.', 'Encrypted before leaving your device; only the Mihrab team can read it.')),
          ]),
        ),
        const SizedBox(height: 10),
        Text(
          i18n.tr('ستظهر في النموذج سطرًا من حروف غير مفهومة، وهذا موقعك بعد تشفيره. وإن رفضت، يُرسل البلاغ دون موقع.',
              'In the form it appears as a line of unreadable characters: that is your location, encrypted. If you decline, the report is sent without it.'),
          style: TextStyle(color: st.muted, fontSize: 12.5, height: 1.5),
        ),
      ],
      actions: [
        mihrabAlertSecondary(st, i18n.tr('دون موقع', 'Without location') + wait, ready ? () => Navigator.pop(context, false) : null),
        mihrabAlertPrimary(st, i18n.tr('أرفقه مشفّرًا', 'Attach encrypted') + wait, ready ? () => Navigator.pop(context, true) : null),
      ],
    );
  }
}

/// For the preview test only.
@visibleForTesting
Widget buildLocationConsentForTest() => const _LocationConsentDialog();

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Text(
      text,
      style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
    );
  }
}

class _PlatformOptionButton extends StatelessWidget {
  const _PlatformOptionButton({
    required this.label,
    required this.selected,
    required this.leading,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Widget leading;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: selected ? p.accentPrimary.withValues(alpha: 0.14) : p.bgPrimary.withValues(alpha: 0.5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? p.accentPrimary : p.borderSubtle, width: selected ? 1.5 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 42,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              leading,
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? p.accentPrimary : p.textPrimary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GoogleGMark extends StatelessWidget {
  const _GoogleGMark({this.size = 18});
  final double size;

  static final ParsedSvg _parsed = parseSvgString(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">'
    '<path fill="#EA4335" d="M24 9.5c3.54 0 6.71 1.22 9.21 3.6l6.85-6.85C35.9 2.38 30.47 0 24 0 14.62 0 6.51 5.38 2.56 13.22l7.98 6.19C12.43 13.72 17.74 9.5 24 9.5Z"/>'
    '<path fill="#4285F4" d="M46.98 24.55c0-1.57-.15-3.09-.38-4.55H24v9.02h12.94c-.58 2.96-2.22 5.48-4.76 7.18l7.73 6C44.42 38.04 46.98 31.9 46.98 24.55Z"/>'
    '<path fill="#FBBC05" d="M10.53 28.59a14.41 14.41 0 0 1 0-9.18l-7.98-6.19a24 24 0 0 0 0 21.56Z"/>'
    '<path fill="#34A853" d="M24 48c6.48 0 11.93-2.13 15.91-5.8l-7.73-6c-2.15 1.45-4.92 2.3-8.18 2.3-6.26 0-11.57-4.22-13.47-9.91l-7.98 6.19C6.51 42.62 14.62 48 24 48Z"/>'
    '</svg>',
  );

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _ParsedSvgPainter(_parsed)),
    );
  }
}

class _ParsedSvgPainter extends CustomPainter {
  const _ParsedSvgPainter(this.svg);
  final ParsedSvg svg;

  @override
  void paint(Canvas canvas, Size size) => svg.paintTo(canvas, size);

  @override
  bool shouldRepaint(covariant _ParsedSvgPainter old) => old.svg != svg;
}

class _BackTitle extends StatelessWidget {
  const _BackTitle({required this.title, required this.onBack});

  final String title;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Row(
      children: [
        IconButton(
          tooltip: MihrabI18n.of(context).tr('رجوع', 'Back'),
          icon: Icon(Icons.arrow_back_rounded, color: p.textPrimary),
          onPressed: onBack,
        ),
        const SizedBox(width: 4),
        Expanded(child: Text(title, style: mihrabDisplayStyle(context, fontSize: 19))),
      ],
    );
  }
}

// Isolated left-to-right so the date and time keep their order in Arabic text.
String _when(Object? at) => '\u2066${'${at ?? ''}'.replaceFirst('T', '  ')}\u2069';

/// The report log: the reports prepared on this phone, newest first, and the button for a new one.
/// The log never leaves the phone.
class _ReportLog extends StatefulWidget {
  const _ReportLog({
    required this.reports,
    required this.sectionLabel,
    required this.typeLabel,
    required this.onNew,
    required this.onOpen,
  });

  final List<Map<String, Object?>> reports;
  final String Function(Object? section) sectionLabel;
  final String Function(Object? type) typeLabel;
  final VoidCallback onNew;
  final void Function(Map<String, Object?> report) onOpen;

  @override
  State<_ReportLog> createState() => _ReportLogState();
}

class _ReportLogState extends State<_ReportLog> {
  bool _howOpen = false;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 17, color: p.accentPrimary),
              const SizedBox(width: 8),
              Expanded(child: Text(text, style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5))),
            ],
          ),
        );
    return MihrabCardPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(i18n.tr('الإبلاغ عن خطأ أو إرسال ملاحظات', 'Report a Bug or Send Feedback'), style: mihrabDisplayStyle(context, fontSize: 19)),
          const SizedBox(height: 12),
          // How reports are handled: folded by default, so the form itself stays short.
          Container(
            decoration: BoxDecoration(
              color: p.bgSecondary.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: p.borderSubtle),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InkWell(
                  onTap: () => setState(() => _howOpen = !_howOpen),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Icon(Icons.shield_outlined, size: 18, color: p.textSecondary),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            i18n.tr('كيف نتعامل مع بلاغاتك', 'How we handle your reports'),
                            style: TextStyle(color: p.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Icon(_howOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: p.textSecondary),
                      ],
                    ),
                  ),
                ),
                if (_howOpen) ...[
                  point(Icons.send_outlined, i18n.tr(
                    'التطبيق لا يرسل شيئًا بنفسه: يفتح GitHub أو استمارة Google معبّأة، وأنت من يضغط «إرسال».',
                    'The app sends nothing itself: it opens GitHub or a pre-filled Google Form, and you press Send.',
                  )),
                  point(Icons.public_rounded, i18n.tr(
                    'بلاغات GitHub عامة يراها الجميع، ولا يُرفق بها موقعك أبدًا. بلاغات Google خاصة بفريق محراب.',
                    'GitHub issues are public and never carry your location. Google Forms reports are private to the Mihrab team.',
                  )),
                  point(Icons.lock_outline_rounded, i18n.tr(
                    'موقعك لا يُرفق إلا ببلاغات Google، وبعد موافقتك، ومشفّرًا لا يقرؤه إلا فريق محراب.',
                    'Your location is attached only to Google Forms reports, after you agree, encrypted so only the Mihrab team can read it.',
                  )),
                  point(Icons.tag_rounded, i18n.tr(
                    'لكل بلاغ عبر Google رقم عشوائي لا يدل عليك، تطلب به حذف بلاغك من صفحة تفاصيله.',
                    'Each Google Forms report has a random number that says nothing about you; use it to ask us to delete the report.',
                  )),
                  point(Icons.phone_android_rounded, i18n.tr(
                    'هذا السجل محفوظ على هاتفك فقط، ولا يُرسل منه شيء.',
                    'This log is kept only on your phone; nothing in it is sent.',
                  )),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(i18n.tr('بلاغاتي', 'My reports'), style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700)),
          if (widget.reports.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(i18n.tr('لا بلاغات بعد.', 'No reports yet.'), style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
            ),
          for (final r in widget.reports)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Material(
                color: Colors.transparent,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => widget.onOpen(r),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        r['platform'] == 'github'
                            ? MihrabSvgIcon(innerSvg: MihrabIcons.github, size: 18, color: p.textSecondary)
                            : const _GoogleGMark(size: 17),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.sectionLabel(r['section']),
                                style: TextStyle(color: p.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                              ),
                              if ('${r['details'] ?? ''}'.isNotEmpty)
                                Text(
                                  '${r['details']}',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                                ),
                              const SizedBox(height: 2),
                              Text(
                                [
                                  if (r['type'] != null) widget.typeLabel(r['type']),
                                  i18n.tf('جُهّز {date}', 'Prepared {date}', {'date': _when(r['at'])}),
                                ].join(' · '),
                                style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: p.textSecondary),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 16),
          // New report, below the saved reports.
          MihrabPrimaryButton(
            label: i18n.tr('إضافة بلاغ', 'Add a report'),
            icon: Icons.add_rounded,
            height: 44,
            radius: 14,
            onPressed: widget.onNew,
          ),
        ],
      ),
    );
  }
}

/// One report as it was prepared: the text, and in clear what was attached (the location is shown here as the
/// user's own copy of what we received; it left the phone only encrypted).
class _ReportDetails extends StatelessWidget {
  const _ReportDetails({
    required this.report,
    required this.sectionLabel,
    required this.typeLabel,
    required this.onBack,
    required this.onForget,
    this.onRequestDeletion,
  });

  final Map<String, Object?> report;
  final String sectionLabel;
  final String typeLabel;
  final VoidCallback onBack;
  final Future<void> Function() onForget;
  final Future<bool> Function(String id, String subject, String body)? onRequestDeletion;

  static String _label(String key, MihrabI18n i18n) => switch (key) {
        'AppVersion' => i18n.tr('إصدار التطبيق', 'App version'),
        'Platform' => i18n.tr('المنصة', 'Platform'),
        'OS' => i18n.tr('النظام', 'OS'),
        'Language' => i18n.tr('لغة الواجهة', 'Interface language'),
        'HijriOffset' => i18n.tr('تعديل التاريخ الهجري', 'Hijri offset'),
        'Recitation' => i18n.tr('الرواية', 'Riwaya'),
        'HifzOrder' => i18n.tr('ترتيب الحفظ', 'Memorization order'),
        'MemorizedUnit' => i18n.tr('وحدة الحفظ', 'Memorization unit'),
        'NisabBasis' => i18n.tr('أساس النصاب', 'Nisab basis'),
        'Country' => i18n.tr('البلد', 'Country'),
        'City' => i18n.tr('المدينة', 'City'),
        'TimeZone' => i18n.tr('المنطقة الزمنية', 'Time zone'),
        'Method' => i18n.tr('طريقة الحساب', 'Calculation method'),
        'ZakatCountry' => i18n.tr('بلد الزكاة', 'Zakat country'),
        'Currency' => i18n.tr('العملة', 'Currency'),
        _ => key,
      };

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final id = report['id'] as String?;
    final github = report['platform'] == 'github';
    final tech = (report['tech'] as Map?) ?? const {};
    final place = (report['place'] as Map?) ?? const {};
    TextStyle head = TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700);
    TextStyle body = TextStyle(color: p.textPrimary, fontSize: 13, height: 1.55);
    TextStyle muted = TextStyle(color: p.textSecondary, fontSize: 12, height: 1.5);
    Widget rows(Map entries) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final e in entries.entries)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(width: 120, child: Text(_label('${e.key}', i18n), style: muted)),
                    Expanded(child: Text('${e.value}', style: body)),
                  ],
                ),
              ),
          ],
        );
    return MihrabCardPanel(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _BackTitle(title: sectionLabel, onBack: onBack),
          Text(
            [
              if (report['type'] != null) typeLabel,
              github ? 'GitHub' : 'Google Forms',
              i18n.tf('جُهّز {date}', 'Prepared {date}', {'date': _when(report['at'])}),
            ].join(' · '),
            style: muted,
          ),
          if (id != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Text(i18n.tr('رقم البلاغ', 'Report number'), style: muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    id,
                    textDirection: TextDirection.ltr,
                    textAlign: TextAlign.start,
                    style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontFamily: 'monospace', fontWeight: FontWeight.w600),
                  ),
                ),
                IconButton(
                  tooltip: i18n.tr('نسخ الرقم', 'Copy number'),
                  icon: Icon(Icons.copy_rounded, size: 18, color: p.textSecondary),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: id));
                    showMihrabFeedback(context, i18n.tr('نُسخ رقم البلاغ.', 'Report number copied.'));
                  },
                ),
              ],
            ),
          ],
          if ('${report['details'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(i18n.tr('تفاصيل البلاغ', 'Report Details'), style: head),
            const SizedBox(height: 4),
            SelectableText('${report['details']}', style: body),
          ],
          if ('${report['note'] ?? ''}'.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(i18n.tr('ملاحظة إضافية', 'Additional Note'), style: head),
            const SizedBox(height: 4),
            SelectableText('${report['note']}', style: body),
          ],
          if (report.containsKey('details')) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: p.borderSubtle),
            const SizedBox(height: 12),
            Text(i18n.tr('ما أرسلته إلينا مع هذا البلاغ', 'What this report sent us'), style: head),
            if (tech.isEmpty && place.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(i18n.tr('النص وحده، دون معلومات التطبيق والجهاز.', 'The text only, without app and device info.'), style: muted),
              ),
            if (tech.isNotEmpty) rows(tech),
            if (place.isNotEmpty) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.lock_outline_rounded, size: 16, color: p.accentPrimary),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      i18n.tr('موقعك، وقد وصلنا مشفّرًا لا يقرؤه غير فريق محراب:', 'Your location, which reached us encrypted, readable only by the Mihrab team:'),
                      style: muted,
                    ),
                  ),
                ],
              ),
              rows(place),
            ],
          ],
          const SizedBox(height: 16),
          if (id != null && onRequestDeletion != null)
            MihrabSecondaryButton(
              label: i18n.tr('طلب حذف هذا البلاغ', 'Ask us to delete this report'),
              height: 42,
              radius: 14,
              onPressed: () async {
                // Also English when this language has no translation of the message yet: then it is not repeated.
                final english = i18n.language.code == 'en' || i18n.tr('طلب حذف بلاغ', 'Report deletion request') == 'Report deletion request';
                // The user's language first; English below it as a separate block, unless the app is in English.
                const enBody = 'Hello,\n\n'
                    'Please delete the report I sent through the Mihrab app. Its number is:\n\n'
                    '{id}\n\n'
                    'Thank you.';
                final local = i18n.tr(
                  'السلام عليكم ورحمة الله،\n\n'
                      'أرجو حذف البلاغ الذي أرسلته عبر تطبيق محراب، ورقمه:\n\n'
                      '{id}\n\n'
                      'جزاكم الله خيرًا.',
                  enBody,
                );
                final body = [
                  local.replaceAll('{id}', id),
                  if (!english) '————————————\n\n${enBody.replaceAll('{id}', id)}',
                ].join('\n\n');
                // English subject in every language, so the requests are easy to filter.
                final subject = 'Report deletion request: $id';
                final ok = await onRequestDeletion!(id, subject, body);
                if (!ok && context.mounted) {
                  showMihrabFeedback(
                    context,
                    i18n.tf('لا يوجد تطبيق بريد. أرسل الرقم {id} إلى privacy@mihrabhub.com.',
                        'No mail app found. Send the number {id} to privacy@mihrabhub.com.', {'id': id}),
                  );
                }
              },
            ),
          if (github)
            Text(
              i18n.tr('لحذف بلاغ GitHub أو تعديله، افتحه في GitHub من حسابك.', 'To edit or close a GitHub issue, open it on GitHub from your account.'),
              style: muted,
            ),
          const SizedBox(height: 8),
          TextButton(
            onPressed: onForget,
            child: Text(
              i18n.tr('إزالة من سجلّ الهاتف', 'Remove from this phone'),
              style: TextStyle(color: p.textSecondary, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}
