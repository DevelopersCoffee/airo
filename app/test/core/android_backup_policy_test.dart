@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Every flavor's manifest *replaces* `src/main/AndroidManifest.xml` (see the
/// `sourceSets` block in `app/android/app/build.gradle.kts`), so Android's
/// implicit backup has to be turned off in each one. CI builds only some
/// flavors, so this test stands in for the manifest merge (#2167).
void main() {
  const flavors = ['main', 'coins', 'anya', 'mind', 'tv', 'fireTv'];

  for (final flavor in flavors) {
    test('$flavor manifest turns off Android cloud backup and device '
        'transfer', () {
      final file = File('android/app/src/$flavor/AndroidManifest.xml');
      expect(
        file.existsSync(),
        isTrue,
        reason: 'Run from app/. Looked for ${file.absolute.path}.',
      );
      final declarations = file.readAsStringSync().replaceAll(
        RegExp(r'<!--.*?-->', dotAll: true),
        '',
      );
      final application = RegExp(
        r'<application\b[^>]*>',
        dotAll: true,
      ).firstMatch(declarations)!.group(0)!;

      expect(application, contains('android:allowBackup="false"'));
      expect(application, contains('android:fullBackupContent="false"'));
      expect(
        application,
        contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
      );
    });
  }

  test('data extraction rules exclude every domain from both paths', () {
    final rules = File(
      'android/app/src/main/res/xml/data_extraction_rules.xml',
    ).readAsStringSync().replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    for (final section in ['cloud-backup', 'device-transfer']) {
      final body = RegExp(
        '<$section>(.*?)</$section>',
        dotAll: true,
      ).firstMatch(rules)?.group(1);
      expect(body, isNotNull, reason: 'missing <$section>');
      for (final domain in [
        'root',
        'file',
        'database',
        'sharedpref',
        'external',
      ]) {
        expect(
          body,
          contains('<exclude domain="$domain" path="." />'),
          reason: '$section must exclude $domain',
        );
      }
      expect(body, isNot(contains('<include')));
    }
  });
}
