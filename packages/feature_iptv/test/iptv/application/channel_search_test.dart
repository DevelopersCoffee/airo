import 'package:feature_iptv/application/channel_search.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';

IPTVChannel _channel(String name, {String group = 'News', String? country}) =>
    IPTVChannel(
      id: name,
      name: name,
      streamUrl: 'https://example.com/$name.m3u8',
      group: group,
      country: country,
    );

void main() {
  final library = [
    _channel('Saaj Music', group: 'Music'),
    _channel('Aaj [Geo-blocked]'),
    _channel('Kal Aaj'),
    _channel('Aaj Abroad', country: 'US'),
    _channel('Aaj Tak', country: 'IN'),
    _channel('Raga', group: 'Music', country: 'IN'),
  ];

  List<String> search(String query, {Set<String> hidden = const {}}) => [
    for (final channel in searchChannels(
      channels: library,
      query: query,
      hiddenGroupIds: hidden,
      regionCountry: 'IN',
    ))
      channel.name,
  ];

  test('best name matches first, the viewer country leads', () {
    expect(search(' AAJ '), [
      'Aaj Tak',
      'Aaj Abroad',
      'Kal Aaj',
      'Saaj Music',
      'Aaj [Geo-blocked]',
    ]);
  });

  test('matches category and country words', () {
    expect(search('music india'), ['Raga']);
  });

  test('blank query, no match and hidden groups give nothing', () {
    expect(search('  '), isEmpty);
    expect(search('zzz'), isEmpty);
    expect(search('raga', hidden: {'Music'}), isEmpty);
  });
}
