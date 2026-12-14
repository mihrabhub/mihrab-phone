// Floating Language Picker Dialog matching Capacitor `#mihrab-language-dialog` (`interface-language.js` lines 148-200).
// Opened identically from BOTH the top-bar Globe button AND Settings -> Language row.
// Displays real PNG flag assets (`assets/language-flags/{sa,us,fr,pk,bd,id,tr}.png`),
// localized language name in current UI language, and native language name underneath.
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../perf/mihrab_motion.dart';
import '../theme.dart';
import 'mihrab_icons.dart';
import 'svg_canvas.dart';

const Map<String, String> _flagFileByLangCode = {
  'ar': 'sa',
  'en': 'us',
  'fr': 'fr',
  'ur': 'pk',
  'bn': 'bd',
  'id': 'id',
  'tr': 'tr',
};

/// Returns the bundled PNG flag asset path for a supported interface language code.
String mihrabFlagAssetForCode(String code) {
  final file = _flagFileByLangCode[code] ?? 'sa';
  return 'assets/language-flags/$file.png';
}

/// Localized display names of the 7 supported languages in each UI language (equivalent to `Intl.DisplayNames`).
const Map<String, Map<String, String>> _displayNamesByUiLang = {
  'ar': {
    'ar': 'العربية',
    'en': 'الإنجليزية',
    'id': 'الإندونيسية',
    'ur': 'الأردية',
    'bn': 'البنغالية',
    'fr': 'الفرنسية',
    'tr': 'التركية',
  },
  'en': {
    'ar': 'Arabic',
    'en': 'English',
    'id': 'Indonesian',
    'ur': 'Urdu',
    'bn': 'Bengali',
    'fr': 'French',
    'tr': 'Turkish',
  },
  'fr': {
    'ar': 'Arabe',
    'en': 'Anglais',
    'id': 'Indonésien',
    'ur': 'Ourdou',
    'bn': 'Bengali',
    'fr': 'Français',
    'tr': 'Turc',
  },
  'ur': {
    'ar': 'عربی',
    'en': 'انگریزی',
    'id': 'انڈونیشیائی',
    'ur': 'اردو',
    'bn': 'بنگالی',
    'fr': 'فرانسیسی',
    'tr': 'ترکی',
  },
  'bn': {
    'ar': 'আরবি',
    'en': 'ইংরেজি',
    'id': 'ইন্দোনেশিয়ান',
    'ur': 'উর্দু',
    'bn': 'বাংলা',
    'fr': 'ফরাসি',
    'tr': 'তুর্কি',
  },
  'id': {
    'ar': 'Arab',
    'en': 'Inggris',
    'id': 'Indonesia',
    'ur': 'Urdu',
    'bn': 'Bengali',
    'fr': 'Prancis',
    'tr': 'Turki',
  },
  'tr': {
    'ar': 'Arapça',
    'en': 'İngilizce',
    'id': 'Endonezce',
    'ur': 'Urduca',
    'bn': 'Bengalce',
    'fr': 'Fransızca',
    'tr': 'Türkçe',
  },
};

String localizedLanguageName(String targetCode, String uiLangCode) {
  final table = _displayNamesByUiLang[uiLangCode] ?? _displayNamesByUiLang['en']!;
  return table[targetCode] ?? mihrabLanguageByCode(targetCode).englishName;
}

/// Real PNG flag thumbnail matching Capacitor `.language-flag`.
class MihrabLanguageFlag extends StatelessWidget {
  const MihrabLanguageFlag({
    super.key,
    required this.langCode,
    this.width = 28,
    this.height = 20,
  });

  final String langCode;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: p.borderSubtle, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image.asset(
        mihrabFlagAssetForCode(langCode),
        width: width,
        height: height,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, _, _) => Center(
          child: Text(
            langCode.toUpperCase(),
            style: TextStyle(color: p.accentPrimary, fontSize: 9.5, fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }
}

/// Opens the floating `#mihrab-language-dialog` modal.
Future<void> showMihrabLanguageDialog(
  BuildContext context, {
  required String currentCode,
  required ValueChanged<String> onSelected,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (ctx) => _MihrabLanguageDialog(
      currentCode: currentCode,
      onSelected: onSelected,
    ),
  );
}

class _MihrabLanguageDialog extends StatelessWidget {
  const _MihrabLanguageDialog({
    required this.currentCode,
    required this.onSelected,
  });

  final String currentCode;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: MihrabModalPop(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400, maxHeight: 560),
          child: Container(
            decoration: BoxDecoration(
              color: p.bgSurfaceElevated,
              borderRadius: BorderRadius.circular(22),
              border: Border.all(color: p.borderStrong),
              boxShadow: const [
                BoxShadow(color: Color(0x55000000), blurRadius: 28, offset: Offset(0, 12)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 14, 14, 12),
                  child: Row(
                    children: [
                      MihrabSvgIcon(
                        innerSvg: MihrabIcons.globe,
                        size: 20,
                        color: p.accentPrimary,
                        strokeWidth: 1.7,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          i18n.t('settings.language', i18n.tr('اللغة', 'Language')),
                          style: mihrabDisplayStyle(context, fontSize: 18),
                        ),
                      ),
                      Material(
                        color: p.bgSecondary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                          side: BorderSide(color: p.borderSubtle),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => Navigator.pop(context),
                          child: SizedBox(
                            width: 34,
                            height: 34,
                            child: Center(
                              child: MihrabSvgIcon(
                                innerSvg: MihrabIcons.close,
                                size: 16,
                                color: p.textSecondary,
                                strokeWidth: 2.0,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: p.borderSubtle),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    padding: const EdgeInsets.all(14),
                    itemCount: mihrabLanguages.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, idx) {
                      final lang = mihrabLanguages[idx];
                      final selected = lang.code == currentCode;
                      final localized = localizedLanguageName(lang.code, i18n.language.code);
                      return Material(
                        color: selected
                            ? p.accentPrimary.withValues(alpha: 0.14)
                            : p.bgSecondary.withValues(alpha: 0.72),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(
                            color: selected ? p.accentPrimary : p.borderSubtle,
                            width: selected ? 1.5 : 1,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            Navigator.pop(context);
                            if (lang.code != currentCode) {
                              onSelected(lang.code);
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                            child: Row(
                              children: [
                                MihrabLanguageFlag(langCode: lang.code, width: 32, height: 22),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        localized,
                                        style: TextStyle(
                                          color: p.textPrimary,
                                          fontSize: 14.5,
                                          fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                                          height: 1.25,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Directionality(
                                        textDirection: lang.direction,
                                        child: Text(
                                          lang.nativeName,
                                          style: TextStyle(
                                            color: p.textSecondary,
                                            fontSize: 12,
                                            height: 1.2,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (selected)
                                  Container(
                                    width: 24,
                                    height: 24,
                                    decoration: BoxDecoration(
                                      color: p.accentPrimary,
                                      shape: BoxShape.circle,
                                    ),
                                    alignment: Alignment.center,
                                    child: MihrabSvgIcon(
                                      innerSvg: MihrabIcons.check,
                                      size: 14,
                                      color: p.onAccent,
                                      strokeWidth: 2.4,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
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
}
