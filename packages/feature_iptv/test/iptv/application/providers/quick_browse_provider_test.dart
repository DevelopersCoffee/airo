import 'package:feature_iptv/application/providers/quick_browse_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';

IPTVChannel _channel(
  String name, {
  String group = 'News',
  String? country,
  List<String> languages = const [],
}) => IPTVChannel(
  id: name,
  name: name,
  streamUrl: 'https://example.com/$name.m3u8',
  group: group,
  country: country,
  languages: languages,
);

void main() {
  List<String> names(List<IPTVChannel> channels) => [
    for (final channel in channels) channel.name,
  ];

  test('groups every category, with the viewer country first', () {
    final sections = buildQuickBrowseCategories(
      channels: [
        _channel('Song', group: 'Music'),
        _channel('Blocked [Geo-blocked]', country: 'IN'),
        _channel('Abroad', country: 'US'),
        _channel('Local', country: 'in'),
        _channel('Both', group: 'news;Music', country: 'US'),
        _channel('None', group: 'Undefined'),
        _channel('Hidden', group: 'Secret'),
      ],
      hiddenGroupIds: {'Secret'},
      regionCountry: 'IN',
    );
    expect([for (final s in sections) s.label], ['News', 'Music']);
    expect(names(sections.first.channels), [
      'Local',
      'Abroad',
      'Both',
      'Blocked [Geo-blocked]',
    ]);
    expect(names(sections.last.channels), ['Song', 'Both']);
  });

  test('similar channels share the category, closest match first', () {
    final current = _channel('Now', country: 'IN', languages: ['hin']);
    final categories = buildQuickBrowseCategories(
      channels: [
        _channel('Other', country: 'US', languages: ['eng']),
        _channel('Same country', country: 'IN', languages: ['tel']),
        _channel('Same both', country: 'IN', languages: ['hin']),
        _channel('Gone [Geo-blocked]', country: 'IN', languages: ['hin']),
        _channel('Song', group: 'Music', country: 'IN', languages: ['hin']),
        current,
      ],
    );
    expect(names(similarChannels(current: current, categories: categories)), [
      'Same both',
      'Same country',
      'Other',
    ]);
  });

  test('an uncategorized channel has no similar channels', () {
    final current = _channel('Now', group: 'Undefined');
    expect(similarChannels(current: current, categories: const []), isEmpty);
  });
}
