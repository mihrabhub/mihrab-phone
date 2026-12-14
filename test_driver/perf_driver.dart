// Writes the integration_test perf data to build/perf/perf.json (see integration_test/perf_test.dart).
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
      responseDataCallback: (data) async {
        final dir = Directory('build/perf')..createSync(recursive: true);
        File('${dir.path}/perf.json').writeAsStringSync(const JsonEncoder.withIndent(' ').convert(data));
      },
    );
