import 'package:meta/meta.dart';

import 'llm_device_signals.dart';
import 'llm_hardware_bandwidth_estimator.dart';
import 'soc_bandwidth_table.dart';

/// Specification of a candidate model for on-device execution.
@immutable
class LlmModelCandidate {
  const LlmModelCandidate({
    required this.modelId,
    required this.displayName,
    required this.parameterCount,
    required this.quantizedWeightBytes,
    required this.minMemoryRequiredMb,
    required this.meetingIrQualityScore, // 0.0 - 1.0 Meeting IR F1 benchmark score
  });

  final String modelId;
  final String displayName;
  final int parameterCount;
  final int quantizedWeightBytes;
  final int minMemoryRequiredMb;
  final double meetingIrQualityScore;
}

/// Evaluation score for a candidate along the Fit and Speed axes.
@immutable
class ModelAxisEvaluation {
  const ModelAxisEvaluation({
    required this.candidate,
    required this.isFit,
    required this.fitScore,
    required this.estimatedTokS,
    required this.speedScore,
    required this.compositeRank,
    required this.reason,
  });

  final LlmModelCandidate candidate;

  /// Whether the model fits in available memory with safety margin.
  final bool isFit;

  /// Fit score normalized between 0.0 and 1.0.
  final double fitScore;

  /// Estimated decode tokens per second from the memory-bandwidth model.
  final double estimatedTokS;

  /// Speed score normalized between 0.0 and 1.0 (relative to 15 tok/s target).
  final double speedScore;

  /// Composite score combining quality and speed for ranking among viable models.
  final double compositeRank;

  /// Explanatory summary of this candidate's fit and speed.
  final String reason;

  Map<String, Object?> toMap() => {
    'modelId': candidate.modelId,
    'displayName': candidate.displayName,
    'isFit': isFit,
    'fitScore': double.parse(fitScore.toStringAsFixed(2)),
    'estimatedTokS': double.parse(estimatedTokS.toStringAsFixed(2)),
    'speedScore': double.parse(speedScore.toStringAsFixed(2)),
    'compositeRank': double.parse(compositeRank.toStringAsFixed(3)),
    'reason': reason,
  };
}

/// The outcome of the two-axis model selection engine, including human-readable disclosure reasoning.
@immutable
class LlmModelSelectionResult {
  const LlmModelSelectionResult({
    required this.selectedCandidate,
    required this.backend,
    required this.socEntry,
    required this.userFacingSummary,
    required this.fullExplanation,
    required this.evaluations,
  });

  /// The chosen model candidate (null if no candidate fits safely).
  final LlmModelCandidate? selectedCandidate;

  /// Chosen execution backend.
  final HardwareExecutionBackend backend;

  /// SoC entry matched for memory bandwidth.
  final SoCBandwidthEntry socEntry;

  /// One-line explanation for UI disclosure (#1631 / #1637).
  /// E.g. "Using Gemma 3 1B — best fit for this device"
  final String userFacingSummary;

  /// Detailed technical breakdown for settings / telemetry inspection.
  final String fullExplanation;

  /// All evaluated candidates scored along both axes.
  final List<ModelAxisEvaluation> evaluations;

  Map<String, Object?> toMap() => {
    'selectedModelId': selectedCandidate?.modelId,
    'backend': backend.name,
    'soc': socEntry.toMap(),
    'userFacingSummary': userFacingSummary,
    'fullExplanation': fullExplanation,
    'evaluations': evaluations.map((e) => e.toMap()).toList(growable: false),
  };
}

/// Two-axis model selector implementing the fit-and-speed scoring architecture (#1637).
///
/// Decouples memory residency (Fit) from memory-bandwidth decode throughput (Speed),
/// ensuring the engine picks the highest-quality viable model without causing LMK/Jetsam thrashing.
class LlmTwoAxisModelSelector {
  const LlmTwoAxisModelSelector._();

  /// Standard candidate inventory for on-device Mind intelligence (0.35B - 3.8B band).
  static const List<LlmModelCandidate> defaultCandidates = [
    LlmModelCandidate(
      modelId: 'smollm_360m_q4',
      displayName: 'SmolLM 360M',
      parameterCount: 360000000,
      quantizedWeightBytes: 250000000, // ~250 MB
      minMemoryRequiredMb: 500,
      meetingIrQualityScore: 0.62,
    ),
    LlmModelCandidate(
      modelId: 'qwen25_05b_q4',
      displayName: 'Qwen 2.5 0.5B',
      parameterCount: 500000000,
      quantizedWeightBytes: 450000000, // ~450 MB
      minMemoryRequiredMb: 800,
      meetingIrQualityScore: 0.74,
    ),
    LlmModelCandidate(
      modelId: 'gemma3_1b_q4',
      displayName: 'Gemma 3 1B',
      parameterCount: 1000000000,
      quantizedWeightBytes: 1050000000, // ~1.05 GB
      minMemoryRequiredMb: 1600,
      meetingIrQualityScore: 0.88, // Default flagship meeting candidate
    ),
    LlmModelCandidate(
      modelId: 'qwen25_15b_q4',
      displayName: 'Qwen 2.5 1.5B',
      parameterCount: 1500000000,
      quantizedWeightBytes: 1200000000, // ~1.20 GB
      minMemoryRequiredMb: 1850,
      meetingIrQualityScore: 0.86,
    ),
    LlmModelCandidate(
      modelId: 'qwen25_3b_q4',
      displayName: 'Qwen 2.5 3B',
      parameterCount: 3000000000,
      quantizedWeightBytes: 2100000000, // ~2.10 GB
      minMemoryRequiredMb: 3200,
      meetingIrQualityScore: 0.91,
    ),
    LlmModelCandidate(
      modelId: 'phi4_mini_38b_q4',
      displayName: 'Phi-4-mini 3.8B',
      parameterCount: 3800000000,
      quantizedWeightBytes: 2400000000, // ~2.40 GB
      minMemoryRequiredMb: 3800,
      meetingIrQualityScore: 0.92,
    ),
  ];

  /// Select the optimal model for the given device signals, SoC, and execution backend.
  static LlmModelSelectionResult selectModel({
    required LlmDeviceSignals signals,
    String? socIdentifier,
    HardwareExecutionBackend? preferredBackend,
    List<LlmModelCandidate> candidates = defaultCandidates,
    int contextTokens = 512,
  }) {
    final socEntry = SoCBandwidthTable.lookup(socIdentifier);

    // Pick backend based on platform/chipset if not explicitly preferred
    final backend = preferredBackend ?? _inferBackend(socEntry);

    // Compute effective memory available for inference (approx 45% of total RAM capped by safety margins)
    final effectiveAvailableMemoryMb = (signals.totalRamMb * 0.45).toInt();

    final evaluations = <ModelAxisEvaluation>[];

    for (final candidate in candidates) {
      // 1. Fit Axis: Can model fit into available memory budget?
      final isFit = effectiveAvailableMemoryMb >= candidate.minMemoryRequiredMb;
      final fitRatio = effectiveAvailableMemoryMb / candidate.minMemoryRequiredMb;
      final fitScore = isFit ? 1.0 : (fitRatio).clamp(0.0, 1.0);

      // 2. Speed Axis: Decode tok/s from memory bandwidth formula
      final estimatedTokS = LlmHardwareBandwidthEstimator.estimateDecodeTokS(
        memoryBandwidthGbps: socEntry.memoryBandwidthGbps,
        backend: backend,
        modelWeightBytes: candidate.quantizedWeightBytes,
        contextTokens: contextTokens,
      );

      // Speed score normalized against 15 tok/s target interactive floor
      final speedScore = (estimatedTokS / 15.0).clamp(0.0, 1.0);

      // 3. Composite rank: only viable fits compete
      final compositeRank = isFit
          ? (candidate.meetingIrQualityScore * 0.60 + speedScore * 0.40)
          : 0.0;

      final reason = isFit
          ? '${candidate.displayName} fits (${candidate.minMemoryRequiredMb} MB required / $effectiveAvailableMemoryMb MB budget), est: ${estimatedTokS.toStringAsFixed(1)} tok/s'
          : '${candidate.displayName} exceeds memory budget (${candidate.minMemoryRequiredMb} MB required > $effectiveAvailableMemoryMb MB budget)';

      evaluations.add(
        ModelAxisEvaluation(
          candidate: candidate,
          isFit: isFit,
          fitScore: fitScore,
          estimatedTokS: estimatedTokS,
          speedScore: speedScore,
          compositeRank: compositeRank,
          reason: reason,
        ),
      );
    }

    // Filter viable models and pick highest composite rank
    final viable = evaluations.where((e) => e.isFit).toList();
    viable.sort((a, b) => b.compositeRank.compareTo(a.compositeRank));

    if (viable.isEmpty) {
      return LlmModelSelectionResult(
        selectedCandidate: null,
        backend: backend,
        socEntry: socEntry,
        userFacingSummary: 'No local model fits memory budget — using cloud fallback',
        fullExplanation:
            'Device RAM (${signals.totalRamMb} MB) provides insufficient safe headroom ($effectiveAvailableMemoryMb MB) for local models. Local execution skipped to prevent system OOM.',
        evaluations: evaluations,
      );
    }

    final winner = viable.first;
    final summary = 'Using ${winner.candidate.displayName} — best fit for this device';
    final explanation =
        'Selected ${winner.candidate.displayName} on ${socEntry.canonicalName} (${backend.name.toUpperCase()}): '
        'Fit score 1.00 ($effectiveAvailableMemoryMb MB budget >= ${winner.candidate.minMemoryRequiredMb} MB required), '
        'Estimated throughput ${winner.estimatedTokS.toStringAsFixed(1)} tok/s at ${socEntry.memoryBandwidthGbps} GB/s bandwidth '
        '(${socEntry.provenance.stableId}). IR quality score: ${winner.candidate.meetingIrQualityScore.toStringAsFixed(2)}.';

    return LlmModelSelectionResult(
      selectedCandidate: winner.candidate,
      backend: backend,
      socEntry: socEntry,
      userFacingSummary: summary,
      fullExplanation: explanation,
      evaluations: evaluations,
    );
  }

  static HardwareExecutionBackend _inferBackend(SoCBandwidthEntry soc) {
    if (soc.socId.startsWith('apple_')) {
      return HardwareExecutionBackend.metal;
    }
    if (soc.socId.startsWith('sm8')) {
      return HardwareExecutionBackend.openCl;
    }
    if (soc.socId.startsWith('tensor_')) {
      return HardwareExecutionBackend.openCl;
    }
    return HardwareExecutionBackend.cpu;
  }
}
