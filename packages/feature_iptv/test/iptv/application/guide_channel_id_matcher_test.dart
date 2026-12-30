import 'package:feature_iptv/application/guide_channel_id_matcher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Ids as published by EPGShare01 (IN) and iptv-org on 2026-12-30.
  final matcher = GuideChannelIdMatcher(const [
    'Zee.Telugu.News.in',
    'Jaihind.tv.in',
    'TTN24.in',
    'Colors.HD.in',
    'Colors.SD.in',
    'Sony.Ten.1.HD.in',
    'Sony.Ten.1.in',
    'MTV.HD.in',
    'Discovery+.in',
    'A.B.in',
    'AB.in',
    '1.234',
  ]);

  test('ignores punctuation, case and the feed suffix', () {
    expect(matcher.resolve('ZeeTeluguNews.in@SD'), 'Zee.Telugu.News.in');
    expect(matcher.resolve('JaihindTV.in@SD'), 'Jaihind.tv.in');
    expect(matcher.resolve('ttn24.in'), 'TTN24.in');
  });

  test('uses the playlist quality when the guide lists both', () {
    expect(matcher.resolve('Colors.in@HD'), 'Colors.HD.in');
    expect(matcher.resolve('Colors.in@SD'), 'Colors.SD.in');
    expect(matcher.resolve('Colors.in'), 'Colors.SD.in');
    expect(matcher.resolve('SonyTen1.in@SD'), 'Sony.Ten.1.in');
    expect(matcher.resolve('MTV.in@SD'), 'MTV.HD.in');
  });

  test('never crosses countries or guesses', () {
    expect(matcher.resolve('ZeeTeluguNews.us@SD'), isNull);
    expect(matcher.resolve('ZeeTeluguNews'), isNull);
    expect(matcher.resolve('Zee.in@SD'), isNull);
    expect(matcher.resolve('Discovery.in@SD'), isNull);
    expect(matcher.resolve('1234'), isNull);
    expect(matcher.resolve('A-B.in@SD'), isNull, reason: 'two guide ids fit');
    expect(matcher.resolve('AB.in@SD'), 'AB.in');
  });
}
