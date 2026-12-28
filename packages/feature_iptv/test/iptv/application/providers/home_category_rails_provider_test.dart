import 'package:feature_iptv/application/providers/home_category_rails_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:platform_channels/platform_channels.dart';

IPTVChannel _channel(
  String name, {
  String group = 'News',
  String? country,
  String? logo,
}) => IPTVChannel(
  id: '$group/$name',
  name: name,
  streamUrl: 'https://example.com/$name.m3u8',
  group: group,
  country: country,
  logoUrl: logo,
);

List<IPTVChannel> _many(String group, int count, {String? country}) => [
  for (var i = 0; i < count; i++)
    _channel('$group $i', group: group, country: country),
];

void main() {
  List<String> titles(List<HomeChannelRail> rails) => [
    for (final rail in rails) rail.title,
  ];

  test('orders familiar genres first, then the rest by size', () {
    final rails = buildHomeCategoryRails(
      channels: [
        ..._many('Weather', 3),
        ..._many('Outdoor', 5),
        ..._many('Music', 3),
        ..._many('News', 3),
      ],
    );
    expect(titles(rails), ['News', 'Music', 'Outdoor', 'Weather']);
  });

  test('a channel with combined groups appears in each of them', () {
    final rails = buildHomeCategoryRails(channels: _many('music;Movies', 3));
    expect(titles(rails), ['Movies', 'Music']);
    // The label stays as the playlist wrote it, to match the Guide's filter.
    expect(rails.last.category, 'music');
  });

  test('skips uncategorized, tiny and hidden groups', () {
    final rails = buildHomeCategoryRails(
      channels: [
        ..._many('Undefined', 9),
        ..._many('General', 9),
        ..._many('Shop', 2),
        ..._many('Secret', 9),
        ..._many('News', 3),
      ],
      hiddenGroupIds: {'Secret'},
    );
    expect(titles(rails), ['News']);
  });

  test('caps a row but reports the full count', () {
    final rail = buildHomeCategoryRails(channels: _many('News', 40)).single;
    expect(rail.channels, hasLength(homeRailChannelLimit));
    expect(rail.totalCount, 40);
  });

  test('puts channels with a logo first and geo-blocked ones last', () {
    final picks = pickHomeRailChannels([
      _channel('A [Geo-blocked]', logo: 'https://example.com/a.png'),
      _channel('B'),
      _channel('C', logo: 'https://example.com/c.png'),
    ]);
    expect([for (final c in picks) c.name], ['C', 'B', 'A [Geo-blocked]']);
  });

  test('the viewer region leads each row and gets the first row', () {
    final rails = buildHomeCategoryRails(
      channels: [
        ..._many('News', 3, country: 'US'),
        _channel('Local', country: 'IN'),
        ..._many('Shop', 2, country: 'IN'),
      ],
      regionCountry: 'IN',
    );
    expect(titles(rails), ['From India', 'News', 'From United States']);
    expect(rails[1].channels.first.name, 'Local');
  });

  test('country rows start with the viewer region', () {
    final rails = buildHomeCategoryRails(
      channels: [
        ..._many('Undefined', 6, country: 'US'),
        ..._many('General', 3, country: 'IN'),
      ],
      regionCountry: 'in',
    );
    expect(titles(rails), ['From India', 'From United States']);
  });

  test('a single-country library gets no country row', () {
    expect(
      titles(buildHomeCategoryRails(channels: _many('News', 5, country: 'IN'))),
      ['News'],
    );
  });
}
