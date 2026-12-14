// "Mihrab, renewed": the 1.0.5 release page. The app was rebuilt from the ground up in this release, so instead of
// the small "what's new" dialog it gets a full page: the current logo over a soft glow, then the six main new
// features, then «Start». Shown once on the first open of 1.0.5 (ui-prefs `whatsNewSeen`) and from «About Mihrab».
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';
import '../widgets/svg_canvas.dart';
import 'prayer_screen.dart' show zakatCalculatorSvg;

const String release105 = '1.0.5';

/// Opens the page once per install of this release; does nothing after it was seen.
Future<void> maybeShowRelease105(BuildContext context, AppState state) async {
  if (state.uiPrefs['whatsNewSeen'] == release105) return;
  await state.saveUiPrefs({'whatsNewSeen': release105});
  if (!context.mounted) return;
  await showRelease105(context);
}

Future<void> showRelease105(BuildContext context) => Navigator.of(context).push(
      PageRouteBuilder<void>(
        fullscreenDialog: true,
        transitionDuration: const Duration(milliseconds: 380),
        reverseTransitionDuration: const Duration(milliseconds: 240),
        // Always in Mihrab's Emerald Sanctuary colours, whatever theme the app uses: the page is designed on them.
        pageBuilder: (_, _, _) => Theme(data: mihrabTheme(Brightness.dark), child: const Release105Page()),
        transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: CurvedAnimation(parent: a, curve: Curves.easeOut), child: child),
      ),
    );

class Release105Page extends StatefulWidget {
  const Release105Page({super.key});

  @override
  State<Release105Page> createState() => _Release105PageState();
}

class _Release105PageState extends State<Release105Page> with SingleTickerProviderStateMixin {
  // One timeline: the logo rises in first, then the title, then the features one after another.
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1900))..forward();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  Animation<double> _span(double from, double to) =>
      CurvedAnimation(parent: _c, curve: Interval(from, to, curve: Curves.easeOutCubic));

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final top = p.accentDeep;
    final bottom = Color.lerp(p.accentDeep, Colors.black, 0.55)!;
    final features = <(Object, String, String)>[
      (
        zakatCalculatorSvg,
        i18n.tr('حاسبة الزكاة وسجلّ المال', 'Zakat calculator and money log'),
        i18n.tr('احسب زكاتك بمذهبك أو بمرجع بلدك، وتابع حولك ونصابك، وأرقامك محمية بقفل هاتفك.',
            'Work out your zakat by your madhhab or your country’s authority, follow your hawl and nisab, with your figures behind your phone lock.'),
      ),
      (
        Icons.auto_stories_outlined,
        i18n.tr('خطة الورد', 'Wird plan'),
        i18n.tr('ختمة أو حفظ أو كلاهما، بورد يومي ورحلة على الأجزاء الثلاثين وسلسلة أيامك المتتالية.',
            'A khatma, memorization or both: a daily portion, a journey across the thirty juz’ and your streak of days.'),
      ),
      (
        Icons.calendar_month_outlined,
        i18n.tr('التقويم الهجري', 'Hijri calendar'),
        i18n.tr('تقويم أم القرى مصحّحًا بإعلان بلدك، مع مواقيت كل يوم من الشهر.',
            'Umm al-Qura, corrected by your country’s announcements, with the prayer times of every day of the month.'),
      ),
      (
        Icons.widgets_outlined,
        i18n.tr('ويدجت جديدة', 'New widgets'),
        i18n.tr('الصلاة القادمة ومواقيت اليوم والتسبيح ويوم الزكاة على شاشتك الرئيسية.',
            'The next prayer, today’s times, tasbih and your zakat day on your home screen.'),
      ),
      (
        Icons.apps_rounded,
        i18n.tr('خدمات بلمسة', 'One-tap services'),
        i18n.tr('القبلة والمصحف والأذكار والتسبيح والزكاة من صفحة المواقيت مباشرة.',
            'Qibla, the Mushaf, adhkar, tasbih and zakat, straight from the prayer page.'),
      ),
      (
        Icons.notifications_active_outlined,
        i18n.tr('تذكيرات أذكى', 'Smarter reminders'),
        i18n.tr('أذكار الصباح والمساء والنوم، وتذكيراتك الخاصة دون أن تتعارض مع الأذان.',
            'Morning, evening and sleep adhkar, and your own reminders, never clashing with the adhan.'),
      ),
    ];
    final logo = _span(0, 0.38);
    final title = _span(0.22, 0.55);
    return Scaffold(
      backgroundColor: bottom,
      body: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [top, bottom]),
        ),
        child: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 28, 20, 16),
                  children: [
                    // The logo over a glow in the app's accent.
                    FadeTransition(
                      opacity: logo,
                      child: ScaleTransition(
                        scale: Tween(begin: 0.82, end: 1.0).animate(logo),
                        child: Center(
                          child: Container(
                            width: 190,
                            height: 190,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: RadialGradient(colors: [
                                p.accentPrimary.withValues(alpha: 0.30),
                                p.accentPrimary.withValues(alpha: 0.08),
                                p.accentPrimary.withValues(alpha: 0),
                              ], stops: const [0, 0.55, 1]),
                            ),
                            child: Image.asset('assets/brand/mihrab-mark.png', width: 118, filterQuality: FilterQuality.medium),
                          ),
                        ),
                      ),
                    ),
                    FadeTransition(
                      opacity: title,
                      child: SlideTransition(
                        position: Tween(begin: const Offset(0, 0.25), end: Offset.zero).animate(title),
                        child: Column(
                          children: [
                            const SizedBox(height: 4),
                            Text(
                              i18n.tr('محراب من جديد', 'Mihrab, renewed'),
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w700, height: 1.25),
                            ),
                            const SizedBox(height: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(99),
                                color: Colors.black.withValues(alpha: 0.22),
                                border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
                              ),
                              child: const Text(release105,
                                  textDirection: TextDirection.ltr, style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600)),
                            ),
                            const SizedBox(height: 14),
                            Text(
                              i18n.tr('أعدنا بناء محراب من الأساس: أسرع وأخف، وبميزات جديدة.',
                                  'We rebuilt Mihrab from the ground up: faster, lighter, and with new features.'),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 14.5, height: 1.6),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    for (var i = 0; i < features.length; i++)
                      _FeatureCard(
                        animation: _span(0.42 + i * 0.07, 0.72 + i * 0.05),
                        icon: features[i].$1,
                        title: features[i].$2,
                        line: features[i].$3,
                        accent: p.accentPrimary,
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                child: SizedBox(
                  width: double.infinity,
                  child: MihrabPrimaryButton(
                    label: i18n.tr('ابدأ', 'Start'),
                    height: 50,
                    radius: 16,
                    onPressed: () => Navigator.of(context).pop(),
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

class _FeatureCard extends StatelessWidget {
  const _FeatureCard({required this.animation, required this.icon, required this.title, required this.line, required this.accent});

  final Animation<double> animation;
  /// An [IconData], or the inner SVG of one of the app's own line icons.
  final Object icon;
  final String title;
  final String line;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: Tween(begin: const Offset(0, 0.3), end: Offset.zero).animate(animation),
        child: Container(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            color: Colors.white.withValues(alpha: 0.07),
            border: Border.all(color: Colors.white.withValues(alpha: 0.12)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(shape: BoxShape.circle, color: accent.withValues(alpha: 0.18)),
                alignment: Alignment.center,
                child: icon is String
                    ? MihrabSvgIcon(innerSvg: icon as String, size: 22, strokeWidth: 1.8, color: Color.lerp(accent, Colors.white, 0.35)!)
                    : Icon(icon as IconData, color: Color.lerp(accent, Colors.white, 0.35), size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: const TextStyle(color: Colors.white, fontSize: 15.5, fontWeight: FontWeight.w700, height: 1.35)),
                    const SizedBox(height: 3),
                    Text(line, style: TextStyle(color: Colors.white.withValues(alpha: 0.76), fontSize: 13, height: 1.55)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
