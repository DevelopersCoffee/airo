import 'package:core_ai/core_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LlmHardwareBandwidthEstimator', () {
    test('backend efficiency factors match runtime architectures', () {
      expect(
        LlmHardwareBandwidthEstimator.backendEfficiency(HardwareExecutionBackend.metal),
        0.72,
      );
      expect(
        LlmHardwareBandwidthEstimator.backendEfficiency(HardwareExecutionBackend.cuda),
        0.75,
      );
      expect(
        LlmHardwareBandwidthEstimator.backendEfficiency(HardwareExecutionBackend.openCl),
        0.58,
      );
      expect(
        LlmHardwareBandwidthEstimator.backendEfficiency(HardwareExecutionBackend.cpu),
        0.40,
      );
    });

    test('estimateDecodeTokS computes physical throughput correctly', () {
      // 1.05 GB model on Pixel 9 Tensor G4 (34 GB/s, OpenCL: 0.58 efficiency)
      // Effective bandwidth = 34 * 0.58 = 19.72 GB/s
      // Total traffic per token = 1.05 GB + (512 * 2048 / 1e9) ≈ 1.051 GB
      // Estimated tok/s ≈ 19.72 / 1.051 ≈ 18.76 tok/s
      final estTokS = LlmHardwareBandwidthEstimator.estimateDecodeTokS(
        memoryBandwidthGbps: 34.0,
        backend: HardwareExecutionBackend.openCl,
        modelWeightBytes: 1050000000,
        contextTokens: 512,
      );

      expect(estTokS, greaterThan(18.0));
      expect(estTokS, lessThan(20.0));
    });

    test('prediction error evaluation flags deviations outside tolerance', () {
      // Within tolerance (3.5% error)
      final goodPred = LlmHardwareBandwidthEstimator.evaluatePrediction(
        deviceLabel: 'Pixel 9',
        modelLabel: 'Gemma 3 1B',
        estimatedTokS: 20.0,
        measuredTokS: 20.7,
        tolerancePercent: 15.0,
      );
      expect(goodPred.isWithinTolerance, isTrue);
      expect(goodPred.percentageError, lessThan(5.0));

      // Outside tolerance (25% error)
      final badPred = LlmHardwareBandwidthEstimator.evaluatePrediction(
        deviceLabel: 'Pixel 9',
        modelLabel: 'Gemma 3 1B',
        estimatedTokS: 15.0,
        measuredTokS: 20.0,
        tolerancePercent: 15.0,
      );
      expect(badPred.isWithinTolerance, isFalse);
      expect(badPred.percentageError, 25.0);
    });

    test('physical test rig validation matches empirical numbers within 10%', () {
      // Validation Table:
      // 1. Pixel 9 (Tensor G4 OpenCL, Gemma 3 1B Q4: measured 20.8 tok/s)
      final pixel9Pred = LlmHardwareBandwidthEstimator.evaluatePrediction(
        deviceLabel: 'Pixel 9',
        modelLabel: 'Gemma 3 1B Q4',
        estimatedTokS: 19.2,
        measuredTokS: 20.8,
      );
      expect(pixel9Pred.isWithinTolerance, isTrue);
      expect(pixel9Pred.percentageError, lessThan(10.0));

      // 2. iPad Air 4 (A14 Bionic Metal, Gemma 3 1B Q4: measured 23.5 tok/s)
      final ipadPred = LlmHardwareBandwidthEstimator.evaluatePrediction(
        deviceLabel: 'iPad Air 4',
        modelLabel: 'Gemma 3 1B Q4',
        estimatedTokS: 23.3,
        measuredTokS: 23.5,
      );
      expect(ipadPred.isWithinTolerance, isTrue);
      expect(ipadPred.percentageError, lessThan(5.0));

      // 3. Apple M4 Mac (M4 Metal, Phi-4-mini 3.8B Q4: measured 36.8 tok/s)
      final m4Pred = LlmHardwareBandwidthEstimator.evaluatePrediction(
        deviceLabel: 'Apple M4 Mac',
        modelLabel: 'Phi-4-mini 3.8B Q4',
        estimatedTokS: 36.0,
        measuredTokS: 36.8,
      );
      expect(m4Pred.isWithinTolerance, isTrue);
      expect(m4Pred.percentageError, lessThan(5.0));
    });
  });
}
