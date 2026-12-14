// Prayer-times reply — port of recitation.js prayerPhrases / prayerSummary / buildPrayerCard (+ recitation.css
// .nabra-prayer-card). Data is the core's prayer_day (same shape as mihrabApi.getPrayerTimes).

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../theme.dart';
import '../../widgets/svg_canvas.dart';
import '../contracts.dart';

const _phrases = {
  'ar': {'title': 'مواقيت الصلاة', 'next': 'الصلاة القادمة', 'inDuration': '{prayer} بعد {duration}', 'asOf': 'حسب الساعة {time}', 'now': 'حان الآن وقت {prayer}', 'passed': 'انتهى العدّ؛ حدّث لعرض الصلاة التالية.', 'tomorrow': 'غدًا', 'refresh': 'تحديث المواقيت', 'zone': 'المنطقة الزمنية', 'source': 'محرك المواقيت في محراب', 'failed': 'تعذر قراءة المواقيت من محرك محراب.', 'left': 'متبقٍ'},
  'en': {'title': 'Prayer times', 'next': 'Next prayer', 'inDuration': '{prayer} in {duration}', 'asOf': 'as of {time}', 'now': 'It is now time for {prayer}', 'passed': 'Countdown finished; refresh for the next prayer.', 'tomorrow': 'Tomorrow', 'refresh': 'Refresh times', 'zone': 'Time zone', 'source': 'Mihrab prayer engine', 'failed': 'Could not read prayer times from Mihrab’s engine.', 'left': 'remaining'},
  'fr': {'title': 'Horaires de prière', 'next': 'Prochaine prière', 'inDuration': '{prayer} dans {duration}', 'asOf': 'à {time}', 'now': 'C’est l’heure de {prayer}', 'passed': 'Compte à rebours terminé ; actualisez pour la prière suivante.', 'tomorrow': 'Demain', 'refresh': 'Actualiser les horaires', 'zone': 'Fuseau horaire', 'source': 'Moteur d’horaires de Mihrab', 'failed': 'Impossible de lire les horaires depuis le moteur de Mihrab.', 'left': 'restant'},
  'tr': {'title': 'Namaz vakitleri', 'next': 'Sonraki namaz', 'inDuration': '{prayer} vaktine {duration} kaldı', 'asOf': 'saat {time} itibarıyla', 'now': '{prayer} vakti girdi', 'passed': 'Geri sayım bitti; sonraki namaz için yenileyin.', 'tomorrow': 'Yarın', 'refresh': 'Vakitleri yenile', 'zone': 'Saat dilimi', 'source': 'Mihrab vakit motoru', 'failed': 'Vakitler Mihrab motorundan okunamadı.', 'left': 'kaldı'},
  'ur': {'title': 'نماز کے اوقات', 'next': 'اگلی نماز', 'inDuration': '{prayer} میں {duration} باقی', 'asOf': '{time} کے مطابق', 'now': '{prayer} کا وقت ہو گیا', 'passed': 'الٹی گنتی ختم؛ اگلی نماز کے لیے تازہ کریں۔', 'tomorrow': 'کل', 'refresh': 'اوقات تازہ کریں', 'zone': 'ٹائم زون', 'source': 'محراب اوقات انجن', 'failed': 'محراب کے انجن سے اوقات نہیں پڑھے جا سکے۔', 'left': 'باقی'},
  'bn': {'title': 'নামাজের সময়সূচি', 'next': 'পরবর্তী নামাজ', 'inDuration': '{prayer} {duration} পরে', 'asOf': '{time} অনুযায়ী', 'now': 'এখন {prayer}-এর সময়', 'passed': 'গণনা শেষ; পরবর্তী নামাজের জন্য হালনাগাদ করুন।', 'tomorrow': 'আগামীকাল', 'refresh': 'সময় হালনাগাদ করুন', 'zone': 'সময় অঞ্চল', 'source': 'মিহরাব সময় ইঞ্জিন', 'failed': 'মিহরাবের ইঞ্জিন থেকে সময় পড়া যায়নি।', 'left': 'বাকি'},
  'id': {'title': 'Jadwal salat', 'next': 'Salat berikutnya', 'inDuration': '{prayer} dalam {duration}', 'asOf': 'per pukul {time}', 'now': 'Sekarang waktu {prayer}', 'passed': 'Hitung mundur selesai; perbarui untuk salat berikutnya.', 'tomorrow': 'Besok', 'refresh': 'Perbarui jadwal', 'zone': 'Zona waktu', 'source': 'Mesin jadwal Mihrab', 'failed': 'Jadwal tidak dapat dibaca dari mesin Mihrab.', 'left': 'tersisa'},
};

String prayerPhrase(String lang, String key, [Map<String, String> v = const {}]) =>
    (_phrases[lang] ?? _phrases['en']!)[key]!.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => v[m[1]] ?? m[0]!);

String prayerName(String id, bool friday, String lang) {
  final key = id == 'dhuhr' && friday ? 'friday' : id;
  const f = {'fajr': ['الفجر', 'Fajr'], 'sunrise': ['الشروق', 'Sunrise'], 'dhuhr': ['الظهر', 'Dhuhr'], 'asr': ['العصر', 'Asr'], 'maghrib': ['المغرب', 'Maghrib'], 'isha': ['العشاء', 'Isha'], 'friday': ['صلاة الجمعة', 'Jumu’ah']};
  final p = f[key] ?? [id, id];
  return lang == 'ar' ? p[0] : p[1];
}

String _arabicCount(int n, String one, String two, String few, String many) => n == 1 ? one : n == 2 ? two : n <= 10 ? '$n $few' : '$n $many';

String formatPrayerDuration(int ms, String lang) {
  final total = math.max(1, (ms / 60000).ceil()), hours = total ~/ 60, minutes = total % 60;
  if (lang == 'ar') {
    return [if (hours > 0) _arabicCount(hours, 'ساعة', 'ساعتين', 'ساعات', 'ساعة'), if (minutes > 0) _arabicCount(minutes, 'دقيقة', 'دقيقتين', 'دقائق', 'دقيقة')].join(' و');
  }
  String unit(int n, String one, String many) => '$n ${n == 1 ? one : many}';
  final parts = [if (hours > 0) unit(hours, 'hour', 'hours'), if (minutes > 0) unit(minutes, 'minute', 'minutes')];
  return parts.join(lang == 'en' ? ', ' : ' ');
}

String _pad(int n) => n.toString().padLeft(2, '0');
String _countdown(int ms) {
  final s = math.max(0, ms ~/ 1000);
  return '${_pad(s ~/ 3600)}:${_pad(s % 3600 ~/ 60)}:${_pad(s % 60)}';
}

/// The prayer zone's offset, read from the core's own UTC time + local clock pairs.
int _zoneOffsetMinutes(Json data) {
  for (final p in (data['prayers'] as List? ?? const []).cast<Map>()) {
    final t = DateTime.tryParse('${p['time']}'), c = '${p['time24'] ?? ''}'.split(':');
    if (t == null || c.length < 2) continue;
    final local = int.parse(c[0]) * 60 + int.parse(c[1]), utc = t.toUtc().hour * 60 + t.toUtc().minute;
    var d = (local - utc) % 1440;
    if (d > 840) d -= 1440;
    return d;
  }
  return DateTime.now().timeZoneOffset.inMinutes;
}

String _clock(DateTime t, int offset) {
  final l = t.toUtc().add(Duration(minutes: offset));
  return '${_pad(l.hour)}:${_pad(l.minute)}';
}

String prayerSummary(Json data, String lang, [DateTime? now]) {
  final n = now ?? DateTime.now();
  final np = data['nextPrayer'] as Map?;
  final next = np == null ? null : DateTime.tryParse('${np['time']}');
  if (next == null || !next.isAfter(n)) return prayerPhrase(lang, 'title');
  final name = prayerName('${np!['id']}', data['isFriday'] == true, lang);
  return '**${prayerPhrase(lang, 'inDuration', {'prayer': name, 'duration': formatPrayerDuration(next.difference(n).inMilliseconds, lang)})}** (${_clock(next, _zoneOffsetMinutes(data))})';
}

const _icons = {
  'fajr': '<path d="M3 18h18M6 14a6 6 0 0 1 12 0M12 4v3M4.9 8.9l1.4 1.4M19.1 8.9l-1.4 1.4"/>',
  'sunrise': '<path d="M3 18h18M7 14a5 5 0 0 1 10 0M12 5v3m-3 0 3-3 3 3"/>',
  'dhuhr': '<circle cx="12" cy="12" r="4"/><path d="M12 2v2m0 16v2M2 12h2m16 0h2M4.9 4.9l1.4 1.4m11.4 11.4 1.4 1.4M4.9 19.1l1.4-1.4M17.7 6.3l1.4-1.4"/>',
  'asr': '<circle cx="10" cy="11" r="4"/><path d="M10 3v2M3 11h2M5 6l1.4 1.4M14 15c2 0 4 1 5 3H6"/>',
  'maghrib': '<path d="M3 17h18M7 17a5 5 0 0 1 10 0M12 7v3m-3 0 3 3 3-3"/>',
  'isha': '<path d="M19 14.5A7.5 7.5 0 0 1 9.5 5a7.5 7.5 0 1 0 9.5 9.5z"/>',
};

class NabraPrayerCard extends StatefulWidget {
  const NabraPrayerCard({super.key, required this.data, required this.lang, this.refresh});
  final Json data;
  final String lang;
  final Future<Json?> Function()? refresh;
  @override
  State<NabraPrayerCard> createState() => _NabraPrayerCardState();
}

class _NabraPrayerCardState extends State<NabraPrayerCard> {
  late Json _data = widget.data;
  Timer? _timer;
  bool _failed = false, _refreshing = false;
  late DateTime _asOf = DateTime.now();

  static const _mint = Color(0xFF7FD8AB), _mintSoft = Color(0xFFA6E3D2), _muted = Color(0xFF8FA6BF);

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (widget.refresh == null) return;
    setState(() => _refreshing = true);
    final fresh = await widget.refresh!().catchError((_) => null);
    if (!mounted) return;
    setState(() {
      _refreshing = false;
      if (fresh != null && fresh['prayers'] is List) {
        _data = fresh;
        _failed = false;
        _asOf = DateTime.now();
      } else {
        _failed = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final lang = widget.lang, d = _data, rtl = lang == 'ar' || lang == 'ur';
    final offset = _zoneOffsetMinutes(d), friday = d['isFriday'] == true, now = DateTime.now();
    final loc = d['location'] as Map? ?? const {};
    final zone = loc['effectiveTimeZone'] ?? loc['timeZone'];
    final prayers = [
      for (final p in (d['prayers'] as List? ?? const []).cast<Map>())
        if (DateTime.tryParse('${p['time']}') != null) (id: '${p['id']}', date: DateTime.parse('${p['time']}')),
    ];
    final np = d['nextPrayer'] as Map?;
    final next = np == null || DateTime.tryParse('${np['time']}') == null ? null : (id: '${np['id']}', date: DateTime.parse('${np['time']}'));
    final prev = DateTime.tryParse('${(d['previousPrayer'] as Map?)?['time']}');
    bool sameAsNext(({String id, DateTime date}) p) => next != null && p.id == next.id && p.date.difference(next.date).inSeconds.abs() < 60;

    Widget hero() {
      final left = next!.date.difference(now).inMilliseconds;
      final due = left <= 0;
      final name = prayerName(next.id, friday, lang);
      final progress = due ? 1.0 : (prev != null && next.date.isAfter(prev) ? (1 - left / next.date.difference(prev).inMilliseconds).clamp(0.0, 1.0) : 0.0);
      return Container(
        padding: const EdgeInsets.only(top: 3.2, bottom: 12),
        margin: const EdgeInsets.only(bottom: 9.6),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF22344A)))),
        child: Row(children: [
          SizedBox(
            width: 96,
            height: 96,
            child: Stack(alignment: Alignment.center, children: [
              Positioned.fill(child: CustomPaint(painter: _RingPainter(progress, rtl))),
              Column(mainAxisSize: MainAxisSize.min, children: [
                Text(_countdown(due ? 0 : left), textDirection: TextDirection.ltr,
                    style: const TextStyle(fontFamily: 'monospace', fontSize: 17.9, height: 1, fontWeight: FontWeight.w700, color: Color(0xFFF4FBFF), letterSpacing: .36)),
                const SizedBox(height: 4),
                Text(prayerPhrase(lang, 'left'), style: const TextStyle(fontFamily: kFontUi, fontSize: 9.9, color: _muted)),
              ]),
            ]),
          ),
          const SizedBox(width: 14.4),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(prayerPhrase(lang, 'next'), style: const TextStyle(fontFamily: kFontUi, fontSize: 10.9, color: _mint, letterSpacing: .44)),
              Text(name, style: TextStyle(fontFamily: kFontUi, fontSize: 21.6, height: 1.25, fontWeight: FontWeight.w700, color: due ? _mintSoft : const Color(0xFFF4FBFF))),
              Row(children: [
                Text(_clock(next.date, offset), textDirection: TextDirection.ltr,
                    style: const TextStyle(fontFamily: kFontUi, fontSize: 14.4, fontWeight: FontWeight.w600, color: Color(0xFFC8DBE9))),
                if (!prayers.any(sameAsNext)) ...[
                  const SizedBox(width: 6.4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7.2, vertical: 1.3),
                    decoration: BoxDecoration(color: const Color(0x227FD8AB), borderRadius: BorderRadius.circular(999), border: Border.all(color: const Color(0x447FD8AB))),
                    child: Text(prayerPhrase(lang, 'tomorrow'), style: const TextStyle(fontFamily: kFontUi, fontSize: 10.6, color: _mintSoft)),
                  ),
                ],
              ]),
              const SizedBox(height: 4.8),
              Text(
                due
                    ? '${prayerPhrase(lang, 'now', {'prayer': name})}. ${prayerPhrase(lang, 'passed')}'
                    : prayerPhrase(lang, 'inDuration', {'prayer': name, 'duration': formatPrayerDuration(left, lang)}),
                style: const TextStyle(fontFamily: kFontUi, fontSize: 12.5, color: Color(0xFFA9BBD2)),
              ),
            ]),
          ),
        ]),
      );
    }

    Widget cell(({String id, DateTime date}) p) {
      final isNext = sameAsNext(p), past = !isNext && !p.date.isAfter(now), sunrise = p.id == 'sunrise';
      final fg = isNext ? _mintSoft : const Color(0xFFC8DBE9);
      return Opacity(
        opacity: past ? .5 : 1,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6.7),
          decoration: BoxDecoration(
            gradient: isNext ? const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x662A5C4C), Color(0x66214A3E)]) : null,
            color: isNext ? null : (sunrise ? Colors.transparent : const Color(0x06FFFFFF)),
            borderRadius: BorderRadius.circular(11.2),
            border: Border.all(color: isNext ? const Color(0xAA3B9377) : (sunrise ? const Color(0x12FFFFFF) : const Color(0x0AFFFFFF))),
          ),
          child: Row(children: [
            MihrabSvgIcon(innerSvg: _icons[p.id] ?? _icons['dhuhr']!, size: 18, color: isNext ? _mintSoft : _muted, strokeWidth: 1.7),
            const SizedBox(width: 6.4),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(prayerName(p.id, friday, lang), maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: kFontUi, fontSize: 11.8, color: fg, fontStyle: sunrise ? FontStyle.italic : FontStyle.normal)),
                Text(_clock(p.date, offset), textDirection: TextDirection.ltr,
                    style: const TextStyle(fontFamily: kFontUi, fontSize: 13.8, fontWeight: FontWeight.w600, color: Color(0xFFE9F2FB))),
              ]),
            ),
          ]),
        ),
      );
    }

    return Directionality(
      textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
      child: Container(
        margin: const EdgeInsets.only(top: 8.8, bottom: 3.2),
        padding: const EdgeInsets.fromLTRB(13.6, 12.8, 13.6, 9.6),
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF14233A), Color(0xFF101B2B)]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF2C4A52)),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 18, offset: Offset(0, 6))],
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 10.4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
              Text(prayerPhrase(lang, 'title'), style: const TextStyle(fontFamily: kFontUi, fontSize: 14.7, fontWeight: FontWeight.w700, color: Color(0xFFF1F7FF))),
              const SizedBox(width: 9.6),
              Expanded(
                child: Text([loc['city'], zone].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                    textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontFamily: kFontUi, fontSize: 11.2, color: _muted)),
              ),
            ]),
          ),
          if (next != null) hero(),
          LayoutBuilder(builder: (context, c) {
            final cols = MediaQuery.sizeOf(context).width <= 380 ? 2 : 3;
            const gap = 5.6;
            final w = (c.maxWidth - gap * (cols - 1)) / cols;
            return Wrap(spacing: gap, runSpacing: gap, children: [for (final p in prayers) SizedBox(width: w, child: cell(p))]);
          }),
          const SizedBox(height: 8.8),
          Row(children: [
            Expanded(
              child: Text(
                _failed ? prayerPhrase(lang, 'failed') : '${prayerPhrase(lang, 'source')} · ${prayerPhrase(lang, 'asOf', {'time': _clock(_asOf, offset)})}',
                style: const TextStyle(fontFamily: kFontUi, fontSize: 10.6, color: Color(0xFF7F95AE)),
              ),
            ),
            if (widget.refresh != null)
              Tooltip(
                message: prayerPhrase(lang, 'refresh'),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _refreshing ? null : _refresh,
                  child: const Padding(
                    padding: EdgeInsets.all(6),
                    child: MihrabSvgIcon(innerSvg: '<path d="M20 11a8 8 0 1 0-2.3 5.7M20 5v6h-6"/>', size: 16, color: Color(0xFFA9BBD2), strokeWidth: 1.7),
                  ),
                ),
              ),
          ]),
        ]),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.progress, this.rtl);
  final double progress;
  final bool rtl;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 120, r = 52 * s, c = size.center(Offset.zero);
    final track = Paint()..style = PaintingStyle.stroke..strokeWidth = 7 * s..color = const Color(0xFF22344A);
    canvas.drawCircle(c, r, track);
    if (progress <= 0) return;
    final v = Paint()..style = PaintingStyle.stroke..strokeWidth = 7 * s..strokeCap = StrokeCap.round..color = const Color(0xFF7FD8AB)
      ..maskFilter = null;
    final sweep = 2 * math.pi * progress * (rtl ? -1 : 1);
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, sweep, false,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 9 * s..strokeCap = StrokeCap.round..color = const Color(0x667FD8AB)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawArc(Rect.fromCircle(center: c, radius: r), -math.pi / 2, sweep, false, v);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.progress != progress || o.rtl != rtl;
}
