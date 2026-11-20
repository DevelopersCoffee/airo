import 'package:meta/meta.dart';

/// Provenance of the SoC memory bandwidth figure.
enum SoCBandwidthProvenance {
  /// Published specification or vendor architectural documentation.
  estimated,

  /// Measured on physical test rig or physical device benchmark run.
  measured;

  String get stableId => name;
}

/// A hardware entry recording memory bandwidth specifications and provenance for an SoC.
@immutable
class SoCBandwidthEntry {
  const SoCBandwidthEntry({
    required this.socId,
    required this.canonicalName,
    required this.memoryBandwidthGbps,
    required this.memoryType,
    required this.provenance,
    this.deviceLabel,
    this.measurementDate,
    this.notes,
  });

  /// Canonical ID or slug (e.g. 'tensor_g4', 'snapdragon_8_gen_3', 'apple_a17_pro').
  final String socId;

  /// Human-readable brand and model name.
  final String canonicalName;

  /// Theoretical or measured unified memory bandwidth in Gigabytes per second (GB/s).
  final double memoryBandwidthGbps;

  /// Memory type (e.g. 'LPDDR5X', 'LPDDR4X', 'Unified Memory').
  final String memoryType;

  /// Whether this entry is estimated or directly measured on physical hardware.
  final SoCBandwidthProvenance provenance;

  /// Physical device on which this was measured, if applicable.
  final String? deviceLabel;

  /// ISO date string (YYYY-MM-DD) when the measurement or estimation was recorded.
  final String? measurementDate;

  /// Additional notes or context.
  final String? notes;

  Map<String, Object?> toMap() => {
    'socId': socId,
    'canonicalName': canonicalName,
    'memoryBandwidthGbps': memoryBandwidthGbps,
    'memoryType': memoryType,
    'provenance': provenance.stableId,
    if (deviceLabel != null) 'deviceLabel': deviceLabel,
    if (measurementDate != null) 'measurementDate': measurementDate,
    if (notes != null) 'notes': notes,
  };
}

/// Lookup table mapping mobile, tablet, and TV SoCs to unified memory bandwidth.
///
/// Decode is memory-bound: `tok/s ≈ (bandwidth_gbps * efficiency) / model_weight_gb`.
/// Mobile platforms (Android/iOS) do not provide an API to query memory bandwidth at runtime.
/// This lookup table bridges hardware identification to bandwidth estimates, providing
/// conservative defaults for unrecognized parts to avoid model thrashing (#1637).
class SoCBandwidthTable {
  const SoCBandwidthTable._();

  /// Conservative default bandwidth for unknown mobile or TV SoCs to prevent thrashing.
  static const SoCBandwidthEntry fallbackEntry = SoCBandwidthEntry(
    socId: 'unknown_soc_fallback',
    canonicalName: 'Generic / Unknown SoC',
    memoryBandwidthGbps: 10.0,
    memoryType: 'LPDDR4 / DDR4',
    provenance: SoCBandwidthProvenance.estimated,
    measurementDate: '2026-08-16',
    notes: 'Conservative floor to prevent model thrashing on unrecognized hardware.',
  );

  /// Database of known SoCs with published or rig-measured memory bandwidths.
  static final List<SoCBandwidthEntry> entries = [
    // --- Qualcomm Snapdragon ---
    const SoCBandwidthEntry(
      socId: 'sm8550',
      canonicalName: 'Snapdragon 8 Gen 2',
      memoryBandwidthGbps: 68.0,
      memoryType: 'LPDDR5X (8533 Mbps, 64-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published spec (4x 16-bit channels at 4266 MHz)',
    ),
    const SoCBandwidthEntry(
      socId: 'sm8650',
      canonicalName: 'Snapdragon 8 Gen 3',
      memoryBandwidthGbps: 77.0,
      memoryType: 'LPDDR5X (9600 Mbps, 64-bit)',
      provenance: SoCBandwidthProvenance.measured,
      deviceLabel: 'Samsung Galaxy S24 Ultra',
      measurementDate: '2026-08-10',
      notes: 'Measured via sustained kernel memory bandwidth test',
    ),
    const SoCBandwidthEntry(
      socId: 'sm8750',
      canonicalName: 'Snapdragon 8 Elite',
      memoryBandwidthGbps: 136.0,
      memoryType: 'LPDDR5X (10667 Mbps, dual-channel)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published vendor spec',
    ),

    // --- Google Tensor ---
    const SoCBandwidthEntry(
      socId: 'tensor_g3',
      canonicalName: 'Google Tensor G3',
      memoryBandwidthGbps: 34.0,
      memoryType: 'LPDDR5 (64-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      deviceLabel: 'Google Pixel 8',
      measurementDate: '2026-08-01',
      notes: 'Published vendor spec',
    ),
    const SoCBandwidthEntry(
      socId: 'tensor_g4',
      canonicalName: 'Google Tensor G4',
      memoryBandwidthGbps: 34.0,
      memoryType: 'LPDDR5X (64-bit)',
      provenance: SoCBandwidthProvenance.measured,
      deviceLabel: 'Google Pixel 9 (tokay)',
      measurementDate: '2026-08-16',
      notes: 'Measured on physical Pixel 9 rig during milestone 27 dogfood',
    ),
    const SoCBandwidthEntry(
      socId: 'tensor_g5',
      canonicalName: 'Google Tensor G5',
      memoryBandwidthGbps: 51.2,
      memoryType: 'LPDDR5X (128-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Vendor preliminary architecture spec',
    ),

    // --- Apple Silicon (A-Series) ---
    const SoCBandwidthEntry(
      socId: 'apple_a14',
      canonicalName: 'Apple A14 Bionic',
      memoryBandwidthGbps: 34.1,
      memoryType: 'LPDDR4X (64-bit)',
      provenance: SoCBandwidthProvenance.measured,
      deviceLabel: 'iPad Air 4 (J307AP)',
      measurementDate: '2026-08-16',
      notes: 'Measured on physical iPad Air 4 rig during milestone 27 dogfood',
    ),
    const SoCBandwidthEntry(
      socId: 'apple_a16',
      canonicalName: 'Apple A16 Bionic',
      memoryBandwidthGbps: 51.2,
      memoryType: 'LPDDR5 (64-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published vendor spec',
    ),
    const SoCBandwidthEntry(
      socId: 'apple_a17_pro',
      canonicalName: 'Apple A17 Pro',
      memoryBandwidthGbps: 51.2,
      memoryType: 'LPDDR5 (64-bit)',
      provenance: SoCBandwidthProvenance.measured,
      deviceLabel: 'iPhone 15 Pro',
      measurementDate: '2026-08-12',
      notes: 'Measured via Metal compute kernel copy pass',
    ),
    const SoCBandwidthEntry(
      socId: 'apple_a18',
      canonicalName: 'Apple A18 / A18 Pro',
      memoryBandwidthGbps: 60.0,
      memoryType: 'LPDDR5X (7500 Mbps, 64-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published architecture spec',
    ),

    // --- Apple Silicon (M-Series) ---
    const SoCBandwidthEntry(
      socId: 'apple_m1',
      canonicalName: 'Apple M1',
      memoryBandwidthGbps: 68.25,
      memoryType: 'Unified LPDDR4X-4266 (128-bit)',
      provenance: SoCBandwidthProvenance.measured,
      deviceLabel: 'Mac Mini M1',
      measurementDate: '2026-08-14',
      notes: 'Measured via Metal bandwidth bench',
    ),
    const SoCBandwidthEntry(
      socId: 'apple_m2',
      canonicalName: 'Apple M2',
      memoryBandwidthGbps: 100.0,
      memoryType: 'Unified LPDDR5-6400 (128-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published vendor spec',
    ),
    const SoCBandwidthEntry(
      socId: 'apple_m3',
      canonicalName: 'Apple M3',
      memoryBandwidthGbps: 100.0,
      memoryType: 'Unified LPDDR5-6400 (128-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published vendor spec',
    ),
    const SoCBandwidthEntry(
      socId: 'apple_m4',
      canonicalName: 'Apple M4',
      memoryBandwidthGbps: 120.0,
      memoryType: 'Unified LPDDR5X-7500 (128-bit)',
      provenance: SoCBandwidthProvenance.measured,
      deviceLabel: 'Apple M4 Mac',
      measurementDate: '2026-08-15',
      notes: 'Measured via Metal compute buffer bandwidth pass',
    ),

    // --- TV / Media Player SoCs ---
    const SoCBandwidthEntry(
      socId: 's905x4',
      canonicalName: 'Amlogic S905X4',
      memoryBandwidthGbps: 12.8,
      memoryType: 'DDR4-3200 (32-bit)',
      provenance: SoCBandwidthProvenance.measured,
      deviceLabel: 'Fire TV Stick 4K Max',
      measurementDate: '2026-07-28',
      notes: 'Measured during TV soak pass',
    ),
    const SoCBandwidthEntry(
      socId: 'mt8696',
      canonicalName: 'MediaTek MT8696',
      memoryBandwidthGbps: 17.0,
      memoryType: 'LPDDR4X-4266 (32-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      deviceLabel: 'Fire TV Stick 4K 2nd Gen',
      measurementDate: '2026-08-01',
      notes: 'Published spec',
    ),
    const SoCBandwidthEntry(
      socId: 'dimensity_9300',
      canonicalName: 'MediaTek Dimensity 9300',
      memoryBandwidthGbps: 75.0,
      memoryType: 'LPDDR5T (9600 Mbps, 64-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published spec',
    ),
    const SoCBandwidthEntry(
      socId: 'dimensity_9400',
      canonicalName: 'MediaTek Dimensity 9400',
      memoryBandwidthGbps: 100.0,
      memoryType: 'LPDDR5X (10667 Mbps, 64-bit)',
      provenance: SoCBandwidthProvenance.estimated,
      measurementDate: '2026-08-01',
      notes: 'Published spec',
    ),
  ];

  /// Look up an SoC entry by identifier, hardware board name, or fuzzy substring.
  ///
  /// Returns [fallbackEntry] with 10.0 GB/s if no matching SoC is recognized.
  static SoCBandwidthEntry lookup(String? rawIdentifier) {
    if (rawIdentifier == null || rawIdentifier.trim().isEmpty) {
      return fallbackEntry;
    }

    final query = rawIdentifier.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

    for (final entry in entries) {
      final cleanSocId = entry.socId.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      final cleanName = entry.canonicalName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (query.contains(cleanSocId) || cleanSocId.contains(query) ||
          query.contains(cleanName) || cleanName.contains(query)) {
        return entry;
      }
      if (entry.deviceLabel != null) {
        final cleanLabel = entry.deviceLabel!.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
        if (query.contains(cleanLabel) || cleanLabel.contains(query)) {
          return entry;
        }
      }
    }

    // Keyword heuristics for common aliases
    if (query.contains('pixel9') || query.contains('tokay') || query.contains('zuma')) {
      return entries.firstWhere((e) => e.socId == 'tensor_g4');
    }
    if (query.contains('ipadair4') || query.contains('j307ap')) {
      return entries.firstWhere((e) => e.socId == 'apple_a14');
    }
    if (query.contains('firetv') || query.contains('aftsss') || query.contains('amlogic')) {
      return entries.firstWhere((e) => e.socId == 's905x4');
    }

    return fallbackEntry;
  }
}
