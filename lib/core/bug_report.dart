// The feedback link, as mihrab-phone/src/engines/bug-report-engine.js buildReport builds it: a GitHub "new issue"
// page or the Google Form, prefilled. Nothing is sent by the app; the browser opens and the user submits there.
import 'dart:math';

import '../screens/bug_report_panel.dart';

const _issues = 'https://github.com/mihrabhub/mihrab-phone/issues';
const _form = 'https://docs.google.com/forms/d/e/1FAIpQLSdaBg_HnhuzQAMz-E_PLfp2Io2efGXx6LbB60tcystxRpr9Ow/viewform';

// Google Forms field that carries the report ID (GitHub issues are tied to the user's account and need none).
const _reportIdEntry = 'entry.48410127';

// No 0/O, 1/I/L: the ID is read and typed back by people.
const _idAlphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';

/// A new random report ID such as `MR-7K3FQ-9XA2B`: 10 characters from a secure generator, one per report,
/// derived from nothing on the device, so reports cannot be linked to each other or to the user.
String newReportId([Random? random]) {
  final r = random ?? Random.secure();
  String part() => List.generate(5, (_) => _idAlphabet[r.nextInt(_idAlphabet.length)]).join();
  return 'MR-${part()}-${part()}';
}

/// Throws 'Invalid feedback' like the engine when the text is empty or too long.
/// [reportId] is added to the Google Form only.
Uri buildReportUrl(BugReportPayload p, Map<String, String>? context, {String? reportId}) {
  if (p.details.trim().isEmpty || p.details.length > 8000 || p.note.length > 300) throw 'Invalid feedback';
  final technical = p.attachSystemInfo && context != null
      ? context.entries.where((e) => e.value.isNotEmpty).map((e) => '${e.key}: ${e.value}').join('\n')
      : '';
  final title = '[Mihrab] ${p.type} — ${p.section}';
  final body = [
    'Report Type: ${p.type}',
    'Affected Section: ${p.section}',
    'Report Details:\n${p.details}',
    if (technical.isNotEmpty) 'Technical Context:\n$technical',
    if (p.note.trim().isNotEmpty) 'Additional Note:\n${p.note}',
  ].join('\n\n');
  if (p.platform == 'github') {
    return Uri.parse('$_issues/new').replace(queryParameters: {'title': title, 'labels': '${p.type},${p.section}', 'body': body});
  }
  return Uri.parse(_form).replace(queryParameters: {
    'usp': 'pp_url',
    'entry.1660817971': p.type,
    'entry.1255775619': p.section,
    'entry.2019314870': p.details,
    if (technical.isNotEmpty) 'entry.1786272504': technical,
    if (p.note.trim().isNotEmpty) 'entry.639829357': p.note,
    _reportIdEntry: ?reportId,
  });
}
