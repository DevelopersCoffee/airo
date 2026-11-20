import 'package:core_ai/core_ai.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LlmTwoAxisModelSelector', () {
    test('flagship device with ample RAM picks Gemma 3 1B on Metal/OpenCL', () {
      // 12 GB RAM Pixel 9 with Tensor G4
      const signals = LlmDeviceSignals(
        totalRamMb: 12288,
        availableStorageMb: 32000,
        chipsetClass: LlmChipsetClass.flagship,
      );

      final result = LlmTwoAxisModelSelector.selectModel(
        signals: signals,
        socIdentifier: 'tensor_g4',
      );

      expect(result.selectedCandidate, isNotNull);
      // On Pixel 9, Gemma 3 1B or Qwen 2.5 3B fits comfortably
      expect(
        result.selectedCandidate!.modelId,
        anyOf('gemma3_1b_q4', 'qwen25_3b_q4'),
      );
      expect(result.backend, HardwareExecutionBackend.openCl);
      expect(result.userFacingSummary, contains('Using'));
      expect(result.fullExplanation, contains('Google Tensor G4'));
    });

    test('iPad Air 4 (4 GB RAM, A14 Bionic) selects Gemma 3 1B on Metal', () {
      const signals = LlmDeviceSignals(
        totalRamMb: 4096,
        availableStorageMb: 16000,
        chipsetClass: LlmChipsetClass.mainstream,
      );

      final result = LlmTwoAxisModelSelector.selectModel(
        signals: signals,
        socIdentifier: 'apple_a14',
      );

      expect(result.selectedCandidate, isNotNull);
      expect(result.selectedCandidate!.modelId, 'gemma3_1b_q4');
      expect(result.backend, HardwareExecutionBackend.metal);
      expect(result.userFacingSummary, contains('Using Gemma 3 1B'));
      expect(result.fullExplanation, contains('Apple A14 Bionic'));
    });

    test('constrained 2 GB device drops to small model or cloud fallback', () {
      const signals = LlmDeviceSignals(
        totalRamMb: 2048,
        availableStorageMb: 8000,
        chipsetClass: LlmChipsetClass.entry,
      );

      final result = LlmTwoAxisModelSelector.selectModel(
        signals: signals,
        socIdentifier: 'unknown_soc',
      );

      expect(result.selectedCandidate, isNotNull);
      // With ~921 MB effective available budget, SmolLM 360M (500 MB) or Qwen 0.5B (800 MB) fits
      expect(
        result.selectedCandidate!.modelId,
        anyOf('smollm_360m_q4', 'qwen25_05b_q4'),
      );
    });

    test('device with severely constrained RAM (< 1000 MB) falls back to cloud gracefully', () {
      const signals = LlmDeviceSignals(
        totalRamMb: 900,
        availableStorageMb: 4000,
        chipsetClass: LlmChipsetClass.entry,
      );

      final result = LlmTwoAxisModelSelector.selectModel(
        signals: signals,
        socIdentifier: 'unknown_soc',
      );

      expect(result.selectedCandidate, isNull);
      expect(result.userFacingSummary, contains('cloud fallback'));
      expect(result.fullExplanation, contains('insufficient safe headroom'));
    });

    test('selection evaluations map exposes inspectable telemetry for UI', () {
      const signals = LlmDeviceSignals(
        totalRamMb: 8192,
        availableStorageMb: 25000,
      );

      final result = LlmTwoAxisModelSelector.selectModel(
        signals: signals,
        socIdentifier: 'sm8650',
      );

      final map = result.toMap();
      expect(map['selectedModelId'], isNotNull);
      expect(map['soc'], isNotNull);
      expect(map['evaluations'], isNotEmpty);

      final firstEval = (map['evaluations'] as List).first as Map<String, Object?>;
      expect(firstEval['modelId'], isNotNull);
      expect(firstEval['fitScore'], isNotNull);
      expect(firstEval['estimatedTokS'], isNotNull);
      expect(firstEval['speedScore'], isNotNull);
    });
  });
}
