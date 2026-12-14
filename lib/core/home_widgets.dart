// What the home-screen widgets (prayer small/medium/large, tasbih, zakat) are told about the app's look:
// its language (labels, prayer names, direction) and its colors. The widgets are native Android views; they
// draw from this and from the schedule AppState.updateWidget sends with it.
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';

String _hex(Color c) => '#${(c.toARGB32() & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

Map<String, Object?> homeWidgetLook(MihrabI18n i18n, MihrabPalette p) => {
      'rtl': i18n.isRtl,
      'labels': {
        'next': i18n.tr('الصلاة القادمة', 'Next prayer'),
        'remaining': i18n.tr('متبقٍّ', 'remaining'),
        'elapsed': i18n.tr('مضى على الأذان', 'since adhan'),
        'empty': i18n.tr('افتح محراب لتحديث المواقيت', 'Open Mihrab to update the times'),
        'openApp': i18n.tr('فتح التطبيق', 'Open the app'),
        'hawl': i18n.tr('يوم الزكاة', 'Zakat day'),
        'daysLeft': i18n.tf('بعد {n} يومًا', 'in {n} days', {'n': '{n}'}),
        'today': i18n.tr('اليوم', 'Today'),
        'noZakatDay': i18n.tr('حدّد يوم زكاتك من التطبيق', 'Set your zakat day in the app'),
      },
      'prayerNames': {
        for (final id in const ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha']) id: i18n.prayerName(id),
      },
      // The prayer card without its picture: the app's own fallback, accentDeep into a darker shade of it, so the
      // white text reads in light themes too.
      'colors': {
        'top': _hex(p.accentDeep),
        'bottom': _hex(Color.lerp(p.accentDeep, const Color(0xFF000000), 0.45)!),
        'border': _hex(Color.lerp(p.accentDeep, const Color(0xFFFFFFFF), 0.18)!),
        'accent': _hex(p.accentPrimary),
        'onAccent': _hex(p.onAccent),
        'gold': '#EF9F27',
      },
    };
