import 'package:core_ai/core_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('SoCBandwidthTable', () {
    test('contains key mobile, tablet, and TV SoCs', () {
      expect(SoCBandwidthTable.entries, isNotEmpty);
      final socIds = SoCBandwidthTable.entries.map((e) => e.socId).toList();

      expect(socIds, contains('tensor_g4'));
      expect(socIds, contains('sm8650'));
      expect(socIds, contains('apple_a14'));
      expect(socIds, contains('apple_m4'));
      expect(socIds, contains('s905x4'));
    });

    test('every entry has positive bandwidth and valid provenance', () {
      for (final entry in SoCBandwidthTable.entries) {
        expect(entry.memoryBandwidthGbps, greaterThan(0.0));
        expect(entry.canonicalName, isNotEmpty);
        expect(entry.memoryType, isNotEmpty);
        expect(
          entry.provenance,
          anyOf(SoCBandwidthProvenance.estimated, SoCBandwidthProvenance.measured),
        );
      }
    });

    test('lookup resolves exact, substring, and alias queries', () {
      // Direct SoC ID
      expect(SoCBandwidthTable.lookup('tensor_g4').socId, 'tensor_g4');
      expect(SoCBandwidthTable.lookup('sm8650').socId, 'sm8650');

      // Canonical name substring
      expect(SoCBandwidthTable.lookup('Snapdragon 8 Gen 3').socId, 'sm8650');
      expect(SoCBandwidthTable.lookup('Apple M4').socId, 'apple_m4');

      // Rig device aliases
      expect(SoCBandwidthTable.lookup('tokay').socId, 'tensor_g4');
      expect(SoCBandwidthTable.lookup('Pixel 9').socId, 'tensor_g4');
      expect(SoCBandwidthTable.lookup('iPad Air 4').socId, 'apple_a14');
      expect(SoCBandwidthTable.lookup('Fire TV 4K').socId, 's905x4');
    });

    test('unrecognized or null SoC returns conservative fallback entry', () {
      final fallback = SoCBandwidthTable.lookup(null);
      expect(fallback.socId, 'unknown_soc_fallback');
      expect(fallback.memoryBandwidthGbps, 10.0);
      expect(fallback.provenance, SoCBandwidthProvenance.estimated);

      final unknown = SoCBandwidthTable.lookup('SomeRandomChip1234');
      expect(unknown.socId, 'unknown_soc_fallback');
      expect(unknown.memoryBandwidthGbps, 10.0);
    });

    test('toMap serializes all required fields', () {
      final entry = SoCBandwidthTable.lookup('tensor_g4');
      final map = entry.toMap();

      expect(map['socId'], 'tensor_g4');
      expect(map['canonicalName'], 'Google Tensor G4');
      expect(map['memoryBandwidthGbps'], 34.0);
      expect(map['provenance'], 'measured');
      expect(map['deviceLabel'], contains('Pixel 9'));
    });
  });
}
