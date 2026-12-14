// Faithful About Mihrab (`#project-info-dialog`) and Qibla Compass (`#qibla-dialog`) dialogs
// ported directly from Capacitor `mihrab-phone/src/ui/index.html` (lines 837-904) and `qibla.js`.
// Includes clean typed callbacks to connect live compass sensors & external URL launcher.
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../perf/mihrab_motion.dart';
import '../screens/release_105.dart';
import '../theme.dart';
import 'action_feedback.dart';
import 'mihrab_chrome.dart';
import 'mihrab_icons.dart';
import 'qibla_compass_screen.dart';
import 'svg_canvas.dart';

// -----------------------------------------------------------------------------
// 1. ABOUT MIHRAB DIALOG (`#project-info-dialog`, 5 authentic tabs)
// -----------------------------------------------------------------------------

/// Opens the full 5-tab "عن محراب" dialog matching Capacitor `#project-info-dialog`.
Future<void> showAboutMihrabDialog(
  BuildContext context, {
  ValueChanged<String>? onOpenExternalUrl,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _AboutMihrabDialog(onOpenExternalUrl: onOpenExternalUrl),
  );
}

class _AboutMihrabDialog extends StatefulWidget {
  const _AboutMihrabDialog({this.onOpenExternalUrl});
  final ValueChanged<String>? onOpenExternalUrl;

  @override
  State<_AboutMihrabDialog> createState() => _AboutMihrabDialogState();
}

class _AboutMihrabDialogState extends State<_AboutMihrabDialog> {
  int _tab = 0;

  void _handleLink(BuildContext context, String url) {
    if (widget.onOpenExternalUrl != null) {
      widget.onOpenExternalUrl!(url);
      return;
    }
    showMihrabFeedback(context, url);
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final tabs = [
      i18n.t('ui.69ce68c5ed92253c', i18n.tr('غاية المشروع', 'Purpose')),
      i18n.t('ui.e183520e89fec809', i18n.tr('المشروع والخصوصية', 'Project & Privacy')),
      i18n.t('ui.905db3269be84eb4', i18n.tr('الاستخدام', 'Usage Terms')),
      i18n.t('about.credits', i18n.tr('الحقوق والمصادر', 'Credits & Sources')),
      i18n.t('nav.support', i18n.tr('ادعمنا', 'Support')),
    ];

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      child: MihrabModalPop(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560, maxHeight: 680),
          child: Container(
            decoration: BoxDecoration(
              color: p.bgSecondary,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.borderSubtle),
              boxShadow: const [
                BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 14)),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header (verbatim Desktop about-refresh.css: accent title + pill close button)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          i18n.t('nav.about', i18n.tr('عن محراب', 'About Mihrab')),
                          style: mihrabDisplayStyle(context, fontSize: 21, color: p.accentPrimary),
                        ),
                      ),
                      Material(
                        color: p.bgPrimary.withValues(alpha: p.isDark ? 0.35 : 0.25),
                        shape: StadiumBorder(side: BorderSide(color: p.borderSubtle)),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.pop(context),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                            child: Text(
                              i18n.t('action.close', 'إغلاق'),
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Quiet underline tab bar (verbatim from Capacitor about-refresh.css)
                Container(
                  height: 44,
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(color: p.accentPrimary.withValues(alpha: 0.18), width: 1),
                    ),
                  ),
                  child: ListView.builder(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    itemCount: tabs.length,
                    itemBuilder: (_, idx) {
                      final active = idx == _tab;
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _tab = idx),
                        child: Stack(
                          alignment: Alignment.bottomCenter,
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              child: Center(
                                child: Text(
                                  tabs[idx],
                                  style: TextStyle(
                                    color: active ? p.accentPrimary : p.textSecondary,
                                    fontSize: 13.5,
                                    fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                            if (active)
                              Positioned(
                                left: 10,
                                right: 10,
                                bottom: 0,
                                child: Container(
                                  height: 3,
                                  decoration: BoxDecoration(
                                    color: p.accentPrimary,
                                    borderRadius: const BorderRadius.vertical(top: Radius.circular(3)),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),

                // Active Tab Panel (generous editorial padding)
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 20, 20, 22),
                    child: switch (_tab) {
                      0 => _buildPurposeTab(context, p, i18n),
                      1 => _buildPrivacyTab(context, p, i18n),
                      2 => _buildUsageTab(context, p, i18n),
                      3 => _buildRightsTab(context, p, i18n),
                      _ => _buildSupportTab(context, p, i18n),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Section heading (`h3`) matching Desktop: crisp bold `textPrimary` for strong editorial contrast.
  Widget _heading(BuildContext context, MihrabPalette p, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Text(
          text,
          style: TextStyle(
            fontFamily: kFontUi,
            color: p.textPrimary,
            fontSize: 18.5,
            fontWeight: FontWeight.w800,
            height: 1.35,
          ),
        ),
      );

  /// Sub-heading matching Capacitor `about-refresh.css`: 3px start accent bar + 12px start inset.
  Widget _subHeading(MihrabPalette p, String text) => Container(
        margin: const EdgeInsets.only(top: 18, bottom: 8),
        padding: const EdgeInsetsDirectional.only(start: 12),
        decoration: BoxDecoration(
          border: BorderDirectional(
            start: BorderSide(color: p.accentPrimary, width: 3),
          ),
        ),
        child: Text(
          text,
          style: TextStyle(color: p.accentPrimary, fontSize: 14.5, fontWeight: FontWeight.w700),
        ),
      );

  /// Generous reading typography matching Capacitor `about-refresh.css` (14.5px, 1.92 line-height).
  Widget _para(MihrabPalette p, String text, {bool muted = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          text,
          style: TextStyle(
            color: muted ? p.textSecondary : p.textPrimary.withValues(alpha: 0.88),
            fontSize: 14.2,
            height: 1.9,
          ),
        ),
      );

  Widget _buildPurposeTab(BuildContext context, MihrabPalette p, MihrabI18n i18n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(context, p, i18n.t('ui.852433971bbf03a3', i18n.tr('غاية المشروع وهدفه', 'Project Purpose & Goal'))),
        // Opening Waqf dedication quote block (Capacitor about-refresh.css)
        Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 16, 14),
          decoration: BoxDecoration(
            color: p.accentPrimary.withValues(alpha: 0.07),
            borderRadius: const BorderRadiusDirectional.horizontal(end: Radius.circular(12)),
            border: BorderDirectional(
              start: BorderSide(color: p.accentPrimary, width: 3),
            ),
          ),
          child: Text(
            i18n.t(
              'ui.ce5a582d9219fd69',
              i18n.tr(
                'محراب وقفٌ خالصٌ للمسلمين في شتى بقاع الأرض، طُوّر ابتغاءَ وجه الله تعالى ورجاءَ النفع العام؛ ليكون معيناً صادقاً لكل مسلم على إقامة صلاته وحفظ وقته وتعاهد كتاب ربه وذكره في يومه وليلته، سائلين الله أن يبارك فيه ويتقبّله بقبول حسن.',
                'Mihrab is a dedicated non-commercial endowment for Muslims worldwide, built to help every Muslim maintain prayer times, daily Quran routines, adhkar, and beneficial knowledge.',
              ),
            ),
            style: TextStyle(
              color: p.textPrimary.withValues(alpha: 0.92),
              fontSize: 14.3,
              height: 1.92,
            ),
          ),
        ),
        _para(
          p,
          i18n.t(
            'about.purpose',
            i18n.tr(
              'غاية محراب تقليل التشتيت والمساعدة على المحافظة على الفروض والسنن اليومية، وبناء نظام يومي نافع يجمع الصلاة والقرآن والذكر والعلم.',
              'Mihrab aims to reduce distraction and help sustain daily obligatory and sunnah acts in one calm routine.',
            ),
          ),
          muted: true,
        ),
        // Tool note callout (Capacitor about-tool-note)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color: p.accentPrimary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: p.accentPrimary.withValues(alpha: 0.28)),
          ),
          child: Text(
            i18n.t(
              'ui.c49c683bff7beaa8',
              i18n.tr(
                'تذكّر دائماً أن محراب مجرد أداة؛ فالأثر الحقيقي والانتفاع بها يتوقفان على حسن استخدامك للتطبيق وتسخير أدواته فيما ينفعك ويقرّبك إلى الله.',
                'Remember that Mihrab is only a tool; its real benefit depends on how you put it to good use each day.',
              ),
            ),
            style: TextStyle(color: p.textPrimary, fontSize: 13.4, fontWeight: FontWeight.w600, height: 1.75),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.start,
            children: [
              _SvgActionChip(
                svg: MihrabIcons.github,
                label: i18n.t('about.repository', i18n.tr('مستودع المشروع', 'Project Repository')),
                onTap: () => _handleLink(context, 'https://github.com/mihrabhub/mihrab-phone'),
              ),
              _SvgActionChip(
                svg: MihrabIcons.shieldCheck,
                label: i18n.t('ui.23a13bc51d58f3f0', i18n.tr('سياسة الخصوصية', 'Privacy Policy')),
                onTap: () => _handleLink(context, 'https://mihrabhub.github.io/mihrab-phone/privacy/'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Material(
            color: p.accentPrimary,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => setState(() => _tab = 4),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                child: Text(
                  i18n.t('ui.642aded10abd8532', i18n.tr('دعم تطوير المشروع', 'Support Development')),
                  style: TextStyle(color: p.onAccent, fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPrivacyTab(BuildContext context, MihrabPalette p, MihrabI18n i18n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _para(
          p,
          i18n.t(
            'about.features',
            i18n.tr(
              'يضم محراب مواقيت الصلاة، والأحاديث وشروحها، وأوراد القرآن والأذكار، والدروس. يمكنك إنشاء تذكيراتك من قسم الإشعارات.',
              'Mihrab brings together prayer times, hadiths with commentary, Quran routines, adhkar, lessons, and custom reminders.',
            ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: MihrabSecondaryButton(
              label: i18n.t('update.whatsNew', i18n.tr('ما الجديد في محراب؟', "What's new in Mihrab?")),
              height: 36,
              radius: 12,
              onPressed: () => showRelease105(context),
            ),
          ),
        ),
        _subHeading(p, i18n.t('ui.d1f8cda0196b3e4a', i18n.tr('ربط الهاتف والحاسوب', 'Phone & Desktop Sync'))),
        _para(
          p,
          i18n.tr(
            'من الإعدادات ← ربط الأجهزة، يمكنك مشاركة قوائم الاستماع والتذكيرات المخصّصة وإعدادات الأوراد وتقدّمها عبر الشبكة المحلية. ويمكن للهاتف مشاركة موقعه مع الحاسوب في الاتجاه المسموح.',
            'From Settings → Device Link, share playlists, reminders, routines, and location over your local Wi-Fi network with TLS encryption.',
          ),
          muted: true,
        ),
        _subHeading(p, i18n.t('about.privacy', i18n.tr('الخصوصية والتخزين', 'Privacy & Storage'))),
        _para(
          p,
          i18n.tr(
            'تُحفظ الإعدادات وتقدم الأوراد والمواد المخزنة على هاتفك. تحديد الموقع لا يعتمد على عنوان IP. تحميل مواد جديدة أو بث الدروس الصوتية أو فتح رابط خارجي يتصل بمزوّد تلك الخدمة وتطبق سياساته الخاصة.',
            'Settings, routine progress, and cached data stay on your device with zero tracking or cloud accounts.',
          ),
          muted: true,
        ),
        _subHeading(p, i18n.t('ui.e35540b19ec9a7b4', i18n.tr('العمل دون إنترنت', 'Offline First'))),
        _para(
          p,
          i18n.t(
            'about.offline',
            i18n.tr(
              'يمكن حساب المواقيت محلياً وقراءة الأوراد والأحاديث والأذكار والمواد المخزنة دون اتصال. تتطلب المواد الجديدة والمشاهدة الخارجية فقط اتصالاً بالإنترنت.',
              'Prayer calculations, Quran routines, local hadiths, and adhkar work fully offline.',
            ),
          ),
          muted: true,
        ),
        _subHeading(p, i18n.t('ui.946706eb27d9c92f', i18n.tr('الدقة والتحكم', 'Accuracy & Control'))),
        _para(
          p,
          i18n.t(
            'about.prayerTimes',
            i18n.tr(
              'خضع محرك المواقيت المحلي لدراسة علمية ومراجعة دقيقة لمواقيت البلدان للوصول إلى أعلى دقة ممكنة؛ ومع ذلك يُنصح بمراجعة إعدادات منطقتك وتعديل الدقائق عند الحاجة.',
              'The local prayer engine is calibrated for regional accuracy; you can always fine-tune minute adjustments in Region Settings.',
            ),
          ),
          muted: true,
        ),
      ],
    );
  }

  Widget _buildUsageTab(BuildContext context, MihrabPalette p, MihrabI18n i18n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(
          context,
          p,
          i18n.t('ui.5a7994e538df1223', i18n.tr('إتاحة المصدر والاستخدام غير التجاري', 'Source Availability & Non-Commercial Use')),
        ),
        _para(
          p,
          i18n.t(
            'about.noncommercial',
            i18n.tr(
              'المصدر متاح بالكامل للدراسة والاستخدام والتعديل وإعادة النشر للاستخدام غير التجاري، مع احترام الضوابط الشرعية وعدم تحويل المشروع أو نسخة مشتقة منه إلى مصدر للكسب والربح.',
              'The source code is available for study, use, modification, and non-commercial redistribution.',
            ),
          ),
        ),
        _para(
          p,
          i18n.t(
            'ui.a2ed326423ae12f9',
            i18n.tr(
              'يُمنع بيع التطبيق أو النسخ المشتقة، أو فرض اشتراك أو مقابل للوصول إليه، أو توظيفه للإعلانات أو تحقيق ربح من توزيعه.',
              'Selling the app or derivatives, paywalling features, or monetizing with ads is strictly prohibited.',
            ),
          ),
          muted: true,
        ),
        _para(
          p,
          i18n.t(
            'ui.85f24ace9c10ce4e',
            i18n.tr(
              'يجب نسبة الكود الأصلي إلى مطوّره الأصلي وذكر اسم مشروع «محراب» بوضوح في أي نسخة مشتقة أو معدّلة منعاً للتلاعب أو الانتحال.',
              'Derivative works must retain attribution to the original developer and the Mihrab project.',
            ),
          ),
          muted: true,
        ),
      ],
    );
  }

  Widget _buildRightsTab(BuildContext context, MihrabPalette p, MihrabI18n i18n) {
    final sources = <(String, String, String?)>[
      (
        i18n.tr('النص القرآني وخطوطه (حفص وورش) · مجمع الملك فهد لطباعة المصحف الشريف', 'Quran Text & Fonts (Hafs & Warsh) · KFGQPC'),
        'qurancomplex.gov.sa',
        'https://qurancomplex.gov.sa/quran-dev/',
      ),
      (
        i18n.tr('تقسيم المصحف لرواية حفص (الأجزاء والأحزاب والأرباع)', 'Hafs Mushaf Partitions'),
        'Tanzil · CC BY',
        'https://tanzil.net/docs/Quran_Metadata',
      ),
      (
        i18n.tr('التجزئة المغربية لرواية ورش (الأثمان) · نور الدين الأحمدي', 'Warsh Eighth Partitions · Nourredine El-Ahmadi'),
        'Nur al-Hifz · CC BY 4.0',
        'https://github.com/smartmaker-devs/nuralhifz-data',
      ),
      (
        i18n.tr('بيانات أحكام التجويد وتلوينها (رواية حفص)', 'Tajweed Rules Data (Hafs)'),
        'Quran.ws · v0.4.3 · CC BY 4.0',
        'https://github.com/quran-ws/quran-tajweed/tree/v0.4.3',
      ),
      (
        i18n.tr('الأذكار والأدعية المأثورة · كتاب حصن المسلم (الشيخ سعيد القحطاني رحمه الله)', 'Adhkar & Duas · Hisn al-Muslim'),
        i18n.tr('حصن المسلم', 'Hisn al-Muslim'),
        null,
      ),
      (
        i18n.tr('الأحاديث النبوية وشروحها · موسوعة الأحاديث النبوية', 'Hadiths & Commentary'),
        'HadeethEnc.com',
        'https://hadeethenc.com',
      ),
      (
        i18n.tr('مكتبة الدروس الصوتية · تُعرض كما هي دون تعديل', 'Audio Lessons Library · Unaltered'),
        'IslamHouse.com',
        'https://islamhouse.com',
      ),
      (
        i18n.tr('بيانات المدن والمواقع الجغرافية', 'Cities & Geography Data'),
        'GeoNames · CC BY 4.0',
        'https://www.geonames.org',
      ),
      (
        i18n.tr('الخطوط العربية للواجهة', 'Arabic UI Typography'),
        'Amiri · IBM Plex',
        null,
      ),
    ];
    final translations = <(String, String, String?)>[
      (
        i18n.tr('الإنجليزية · مركز رواد الترجمة', 'English · Rowwad Translation Center'),
        'QuranEnc · v1.0.21-csv.1',
        'https://quranenc.com/en/browse/english_rwwad',
      ),
      (
        i18n.tr('الإندونيسية · وزارة الشؤون الدينية الإندونيسية', 'Indonesian · Ministry of Religious Affairs'),
        'QuranEnc · v1.0.1-csv.1',
        'https://quranenc.com/id/browse/indonesian_affairs',
      ),
      (
        i18n.tr('الأردية · محمد إبراهيم جوناكري', 'Urdu · Muhammad Ibrahim Junagarhi'),
        'QuranEnc · v1.1.3-csv.1',
        'https://quranenc.com/ur/browse/urdu_junagarhi',
      ),
      (
        i18n.tr('البنغالية · أبو بكر محمد زكريا', 'Bengali · Abu Bakr Muhammad Zakaria'),
        'QuranEnc · v1.1.1',
        'https://quranenc.com/bn/browse/bengali_zakaria',
      ),
      (
        i18n.tr('الفرنسية · رشيد معاش', 'French · Rashid Maash'),
        'QuranEnc · v1.0.3-csv.1',
        'https://quranenc.com/fr/browse/french_rashid',
      ),
      (
        i18n.tr('التركية · مركز رواد الترجمة', 'Turkish · Rowwad Translation Center'),
        'QuranEnc · v1.0.4-csv.1',
        'https://quranenc.com/tr/browse/turkish_rwwad',
      ),
    ];
    final licenses = <(String, String, String?)>[
      (
        i18n.tr('نصوص تراخيص المكتبات والخطوط والبيانات المستخدمة في محراب', 'License texts for libraries, fonts, and datasets used in Mihrab'),
        'THIRD_PARTY_LICENSES',
        'https://github.com/mihrabhub/mihrab-phone/blob/main/THIRD_PARTY_LICENSES.md',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(context, p, i18n.t('about.credits', i18n.tr('الحقوق والمصادر', 'Credits & Sources'))),
        _para(
          p,
          i18n.t(
            'about.terms',
            i18n.tr(
              'تسري شروط المشروع على الكود الأصلي الذي يملكه مطوروه. تبقى حقوق المكتبات والخطوط والمصادر الخارجية لأصحابها، وتظل رخصها وإشعاراتها واجبة الاحترام.',
              'Third-party libraries, fonts, and Islamic data sources remain the property of their respective authors.',
            ),
          ),
          muted: true,
        ),
        _subHeading(p, i18n.t('about.coreSources', i18n.tr('المصادر الشرعية والبيانات', 'Islamic & Data Sources'))),
        _UnifiedSourceList(items: sources, onOpenUrl: (u) => _handleLink(context, u)),
        _subHeading(p, i18n.t('about.quranTranslations', i18n.tr('ترجمات معاني القرآن', 'Quran Translations'))),
        _UnifiedSourceList(items: translations, onOpenUrl: (u) => _handleLink(context, u)),
        _subHeading(p, i18n.t('about.licenses', i18n.tr('التراخيص', 'Licenses'))),
        _UnifiedSourceList(items: licenses, onOpenUrl: (u) => _handleLink(context, u)),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: p.accentPrimary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.accentPrimary.withValues(alpha: 0.16)),
          ),
          child: Text(
            i18n.t(
              'about.quranSource',
              i18n.tr(
                'لا يُنسب المحتوى العلمي للموسوعات أو تقسيمات المصحف إلى مطوري محراب، ولا ندّعي اعتماد الجهات الناشرة لتجميع التطبيق. قد يختلف عرض الرسم أو دقته على بعض الشاشات والأجهزة، ونرحّب بالإبلاغ عن أي خطأ عبر قسم التبليغ لمراجعته وتصحيحه.',
                'Scholarly content and Mushaf partitions belong to their respective publishers. Please report any display discrepancy via Bug Report.',
              ),
            ),
            style: TextStyle(color: p.textSecondary, fontSize: 12.6, height: 1.75),
          ),
        ),
      ],
    );
  }

  Widget _buildSupportTab(BuildContext context, MihrabPalette p, MihrabI18n i18n) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _heading(context, p, i18n.t('ui.43e71146e63fa71f', i18n.tr('ادعم استمرار محراب', 'Support Mihrab'))),
        _para(
          p,
          i18n.t(
            'about.support',
            i18n.tr(
              'الدعم الوارد من جهة مشروع محراب سيُنفق بإذن الله في تطوير هذا المشروع بالخصوص، ولن يخرج عن إطاره. الدعم اختياري تماماً، ولا يغيّر إتاحة ميزات التطبيق.',
              'Voluntary donations go strictly toward Mihrab development. Support is completely optional and never gates any feature.',
            ),
          ),
        ),
        _para(
          p,
          i18n.t(
            'ui.918ad180d93b7d62',
            i18n.tr(
              'التطبيق متاح للجميع دون دفع. لا يطلب محراب بيانات بطاقتك أو يحتفظ بها.',
              'Mihrab is free for everyone and never collects or stores payment details.',
            ),
          ),
          muted: true,
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: _PayPalSupportButton(
            label: i18n.t('ui.03fd8d971810ed66', i18n.tr('الدعم عبر PayPal', 'Support via PayPal')),
            onPressed: () => _handleLink(context, 'https://paypal.me'),
          ),
        ),
      ],
    );
  }
}

class _PayPalSupportButton extends StatelessWidget {
  const _PayPalSupportButton({required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  // Official PayPal monogram mark (2-tone blue P)
  static final ParsedSvg _paypalSvg = parseSvgString(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">'
    '<path fill="#003087" d="M7.076 21.337H2.47a.641.641 0 0 1-.633-.74L4.944.901C5.026.382 5.474 0 5.998 0h7.46c2.57 0 4.578.543 5.69 1.81 1.01 1.15 1.304 2.42 1.012 4.287-.023.143-.047.288-.077.437-.983 5.05-4.349 6.797-8.647 6.797H9.39c-.524 0-.968.382-1.05.9l-1.264 7.106z"/>'
    '<path fill="#009CDE" d="M20.067 6.534c-.023.143-.047.288-.077.437-.983 5.05-4.349 6.797-8.647 6.797H9.39c-.524 0-.968.382-1.05.9l-1.12 7.106-.318 2.012a.545.545 0 0 0 .538.63h3.776c.459 0 .85-.334.922-.788l.038-.198.732-4.636.047-.256a.933.933 0 0 1 .922-.788h.58c3.76 0 6.705-1.528 7.565-5.946.36-1.847.174-3.388-.777-4.471a3.7 3.7 0 0 0-1.178-.799z"/>'
    '</svg>',
  );

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: p.accentPrimary,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 22,
                height: 22,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: CustomPaint(painter: _AboutSvgPainter(_paypalSvg)),
              ),
              const SizedBox(width: 9),
              Text(
                label,
                style: TextStyle(
                  color: p.onAccent,
                  fontSize: 13.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AboutSvgPainter extends CustomPainter {
  const _AboutSvgPainter(this.svg);
  final ParsedSvg svg;

  @override
  void paint(Canvas canvas, Size size) => svg.paintTo(canvas, size);

  @override
  bool shouldRepaint(covariant _AboutSvgPainter old) => old.svg != svg;
}

/// Unified bordered credit/translation list matching Capacitor `about-refresh.css`:
/// single outer container with 1px hairline dividers between rows and clickable source badges.
class _UnifiedSourceList extends StatelessWidget {
  const _UnifiedSourceList({required this.items, required this.onOpenUrl});
  final List<(String, String, String?)> items;
  final ValueChanged<String> onOpenUrl;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      decoration: BoxDecoration(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.accentPrimary.withValues(alpha: 0.22)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) Divider(height: 1, thickness: 1, color: p.accentPrimary.withValues(alpha: 0.16)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  Text(
                    items[i].$1,
                    style: TextStyle(
                      color: p.textPrimary.withValues(alpha: 0.90),
                      fontSize: 13.2,
                      height: 1.55,
                    ),
                  ),
                  if (items[i].$3 != null)
                    Material(
                      color: p.accentPrimary.withValues(alpha: 0.08),
                      shape: const StadiumBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => onOpenUrl(items[i].$3!),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                          child: Text(
                            items[i].$2,
                            style: TextStyle(
                              color: p.accentPrimary,
                              fontSize: 11.4,
                              fontWeight: FontWeight.w600,
                              decoration: TextDecoration.underline,
                              decorationColor: p.accentPrimary.withValues(alpha: 0.55),
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: p.accentPrimary.withValues(alpha: 0.07),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        items[i].$2,
                        style: TextStyle(
                          color: p.accentPrimary,
                          fontSize: 11.4,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SvgActionChip extends StatelessWidget {
  const _SvgActionChip({required this.svg, required this.label, required this.onTap});
  final String svg;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: p.bgPrimary.withValues(alpha: p.isDark ? 0.30 : 0.22),
      shape: StadiumBorder(side: BorderSide(color: p.borderSubtle)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              MihrabSvgIcon(innerSvg: svg, size: 16, color: p.textPrimary),
              const SizedBox(width: 7),
              Text(
                label,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  decoration: TextDecoration.underline,
                  decorationColor: p.textPrimary.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// 2. QIBLA COMPASS DIALOG (`#qibla-dialog` + `qibla.js` compass rose)
// -----------------------------------------------------------------------------

/// Computes great-circle Qibla bearing in degrees clockwise from True North [0, 360).
double computeQiblaBearing(double latDeg, double lngDeg) {
  const kaabaLat = 21.422487 * math.pi / 180.0;
  const kaabaLng = 39.826206 * math.pi / 180.0;
  final lat = latDeg * math.pi / 180.0;
  final lng = lngDeg * math.pi / 180.0;
  final dLng = kaabaLng - lng;
  final y = math.sin(dLng);
  final x = math.cos(lat) * math.tan(kaabaLat) - math.sin(lat) * math.cos(dLng);
  final bearing = math.atan2(y, x) * 180.0 / math.pi;
  return (bearing + 360.0) % 360.0;
}

/// Opens the Qibla Compass Dialog matching Capacitor `#qibla-dialog`.
/// Opens the full-screen 3D Glass Qibla Compass directly over the app pages.
/// Strictly requires precise device GPS when [isPreciseLocation] is false.
Future<void> showQiblaDialog(
  BuildContext context, {
  required String placeLabel,
  double? lat,
  double? lng,
  double? qiblaBearing,
  double deviceHeading = 0,
  double? accuracyDegrees,
  bool needsCalibration = false,
  String? statusText,
  VoidCallback? onUseDeviceLocation,
  VoidCallback? onUseSavedLocation,
  ValueListenable<double?>? liveHeading,
  ValueListenable<int?>? liveAccuracy,
  bool isPreciseLocation = true,
  Listenable? locationListenable,
  QiblaLocationSnapshot Function()? readLocation,
  Future<String?> Function()? onRequestPreciseLocation,
  Future<QiblaFix> Function()? acquireFix,
  Future<void> Function([String kind])? onOpenSettings,
}) async {
  await Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (_, _, _) => QiblaCompassScreen(
        isPreciseLocation: isPreciseLocation,
        lat: lat,
        lng: lng,
        qiblaBearing: qiblaBearing,
        initialHeading: deviceHeading,
        liveHeading: liveHeading,
        liveAccuracy: liveAccuracy,
        acquireFix: acquireFix,
        onOpenSettings: onOpenSettings,
        locationListenable: locationListenable,
        readLocation: readLocation,
        onRequestPreciseLocation: onRequestPreciseLocation ??
            (onUseDeviceLocation == null
                ? null
                : () async {
                    onUseDeviceLocation();
                    return null;
                  }),
      ),
      transitionsBuilder: (_, anim, _, child) => FadeTransition(opacity: anim, child: child),
    ),
  );
}
