import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/bug_report.dart';
import 'package:mihrab_native/screens/bug_report_panel.dart';

void main() {
  BugReportPayload payload(String platform) => BugReportPayload(
      type: 'Bug', section: 'prayer-calculation', details: 'x', note: '', attachSystemInfo: false, platform: platform);

  test('report IDs are random, readable and never repeat', () {
    final ids = {for (var i = 0; i < 2000; i++) newReportId()};
    expect(ids.length, 2000);
    for (final id in ids) {
      expect(RegExp(r'^MR-[A-HJKMNP-Z2-9]{5}-[A-HJKMNP-Z2-9]{5}$').hasMatch(id), isTrue, reason: id);
    }
  });

  test('the ID goes to the Google Form only', () {
    final form = buildReportUrl(payload('google_forms'), null, reportId: 'MR-AAAAA-BBBBB');
    expect(form.queryParameters['entry.48410127'], 'MR-AAAAA-BBBBB');
    final gh = buildReportUrl(payload('github'), null, reportId: 'MR-AAAAA-BBBBB');
    expect(gh.toString().contains('MR-AAAAA'), isFalse);
    final none = buildReportUrl(payload('google_forms'), null);
    expect(none.queryParameters.containsKey('entry.48410127'), isFalse);
  });
}
