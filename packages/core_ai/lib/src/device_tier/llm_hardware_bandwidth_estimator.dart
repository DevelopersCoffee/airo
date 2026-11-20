import 'package:meta/meta.dart';

import 'soc_bandwidth_table.dart';

/// Backend execution runtime delegate used for estimation.
enum HardwareExecutionBackend {
  cpu,
  metal,
  openCl,
  vulkan,
  cuda,
  npu,
}

/// Prediction accuracy record comparing estimated tok/s against empirical rig measurements.
@immutable
class PredictionErrorResult {
  const PredictionErrorResult({
    required this.deviceLabel,
    required this.modelLabel,
    required this.estimatedTokS,
    required this.measuredTokS,
    required this.percentageError,
    required this.isWithinTolerance,
  });

  final String deviceLabel;
  final String modelLabel;
  final double estimatedTokS;
  final double measuredTokS;
  final double percentageError;
  final bool isWithinTolerance;

  Map<String, Object?> toMap() => {
    'deviceLabel': deviceLabel,
    'modelLabel': modelLabel,
    'estimatedTokS': double.parse(estimatedTokS.toStringAsFixed(2)),
    'measuredTokS': double.parse(measuredTokS.toStringAsFixed(2)),
    'percentageError': double.parse(percentageError.toStringAsFixed(2)),
    'isWithinTolerance': isWithinTolerance,
  };
}

/// Memory-bandwidth decode estimator based on the physical bottleneck of autoregressive inference.
///
/// Autoregressive decoding requires reading the entire quantized model weight matrix from
/// memory for every single emitted token. Decode throughput is therefore upper-bounded by:
///
///   Estimated Decode tok/s = (Memory Bandwidth GB/s * Backend Efficiency) /
///                            (Quantized Model Size GB + KV Cache Overhead GB)
///
/// Methodology references: llmfit (Jones et al.) adapted for mobile, TV, and tablet SoCs (#1637).
class LlmHardwareBandwidthEstimator {
  const LlmHardwareBandwidthEstimator._();

  /// Efficiency factor indicating achievable memory bandwidth under kernel overhead.
  static double backendEfficiency(HardwareExecutionBackend backend) => switch (backend) {
    HardwareExecutionBackend.metal => 0.72,
    HardwareExecutionBackend.cuda => 0.75,
    HardwareExecutionBackend.openCl => 0.58,
    HardwareExecutionBackend.vulkan => 0.60,
    HardwareExecutionBackend.npu => 0.55,
    HardwareExecutionBackend.cpu => 0.40,
  };

  /// Estimates steady-state decode throughput in tokens per second.
  ///
  /// [memoryBandwidthGbps]: Memory bandwidth from [SoCBandwidthTable].
  /// [backend]: Target execution runtime.
  /// [modelWeightBytes]: Size of the quantized model file on disk in bytes.
  /// [contextTokens]: Length of prompt + generation context (defaults to 512 tokens).
  static double estimateDecodeTokS({
    required double memoryBandwidthGbps,
    required HardwareExecutionBackend backend,
    required int modelWeightBytes,
    int contextTokens = 512,
  }) {
    if (memoryBandwidthGbps <= 0 || modelWeightBytes <= 0) {
      return 0.0;
    }

    final efficiency = backendEfficiency(backend);
    final effectiveBandwidthGbps = memoryBandwidthGbps * efficiency;

    // Model weight in Gigabytes (1 GB = 1e9 bytes)
    final modelWeightGb = modelWeightBytes / 1e9;

    // Approximate KV cache footprint per token (~2 KB per token for 1B-3B models)
    final kvCacheGb = (contextTokens * 2048) / 1e9;

    final totalTrafficPerTokenGb = modelWeightGb + kvCacheGb;
    if (totalTrafficPerTokenGb <= 0) return 0.0;

    return effectiveBandwidthGbps / totalTrafficPerTokenGb;
  }

  /// Calculates percentage prediction error and verifies if it is within stated tolerance (e.g. ±15%).
  static PredictionErrorResult evaluatePrediction({
    required String deviceLabel,
    required String modelLabel,
    required double estimatedTokS,
    required double measuredTokS,
    double tolerancePercent = 15.0,
  }) {
    if (measuredTokS <= 0.0) {
      return PredictionErrorResult(
        deviceLabel: deviceLabel,
        modelLabel: modelLabel,
        estimatedTokS: estimatedTokS,
        measuredTokS: measuredTokS,
        percentageError: 0.0,
        isWithinTolerance: true,
      );
    }

    final delta = (estimatedTokS - measuredTokS).abs();
    final percentageError = (delta / measuredTokS) * 100.0;
    final isWithinTolerance = percentageError <= tolerancePercent;

    return PredictionErrorResult(
      deviceLabel: deviceLabel,
      modelLabel: modelLabel,
      estimatedTokS: estimatedTokS,
      measuredTokS: measuredTokS,
      percentageError: percentageError,
      isWithinTolerance: isWithinTolerance,
    );
  }
}
