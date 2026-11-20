import 'dart:async';
import 'package:flutter/foundation.dart';

import 'mind_native_seam_stub.dart'
    if (dart.library.io) 'mind_native_seam_io.dart' as impl;

/// Status of an on-device local model in storage/memory.
enum MindModelStatus {
  unloaded,
  downloading,
  ready,
  failed;

  String get stableId => name;
}

/// Download and unpacking progress for a model asset.
@immutable
class MindDownloadProgress {
  const MindDownloadProgress({
    required this.progress,
    required this.bytesDownloaded,
    required this.totalBytes,
  });

  /// Fraction between 0.0 and 1.0.
  final double progress;

  /// Bytes currently stored.
  final int bytesDownloaded;

  /// Total expected asset size in bytes.
  final int totalBytes;

  Map<String, Object?> toMap() => {
    'progress': progress,
    'bytesDownloaded': bytesDownloaded,
    'totalBytes': totalBytes,
  };
}

/// A transcribed speech segment emitted by whisper/native ASR.
@immutable
class NativeTranscriptSegment {
  const NativeTranscriptSegment({
    required this.id,
    required this.startMs,
    required this.endMs,
    required this.text,
    this.speaker,
    this.confidence = 1.0,
  });

  final String id;
  final int startMs;
  final int endMs;
  final String text;
  final String? speaker;
  final double confidence;

  Map<String, Object?> toMap() => {
    'id': id,
    'startMs': startMs,
    'endMs': endMs,
    'text': text,
    if (speaker != null) 'speaker': speaker,
    'confidence': confidence,
  };
}

/// A structured meeting decision extracted by the on-device LLM.
@immutable
class NativeDecisionRecord {
  const NativeDecisionRecord({
    required this.id,
    required this.statement,
    required this.status,
    this.evidenceSegmentIds = const [],
  });

  final String id;
  final String statement;
  final String status; // 'proposed', 'agreed', 'rejected', 'deferred'
  final List<String> evidenceSegmentIds;

  Map<String, Object?> toMap() => {
    'id': id,
    'statement': statement,
    'status': status,
    'evidenceSegmentIds': evidenceSegmentIds,
  };
}

/// A structured action item extracted from meeting dialogue.
@immutable
class NativeActionItemRecord {
  const NativeActionItemRecord({
    required this.id,
    required this.task,
    required this.status, // 'open', 'in_progress', 'done', 'blocked'
    this.owner,
    this.due,
    this.evidenceSegmentIds = const [],
  });

  final String id;
  final String task;
  final String? owner;
  final String? due;
  final String status;
  final List<String> evidenceSegmentIds;

  Map<String, Object?> toMap() => {
    'id': id,
    'task': task,
    if (owner != null) 'owner': owner,
    if (due != null) 'due': due,
    'status': status,
    'evidenceSegmentIds': evidenceSegmentIds,
  };
}

/// A metric or numeric target captured during the meeting.
@immutable
class NativeMetricRecord {
  const NativeMetricRecord({
    required this.id,
    required this.name,
    required this.value,
    this.unit,
  });

  final String id;
  final String name;
  final String value;
  final String? unit;

  Map<String, Object?> toMap() => {
    'id': id,
    'name': name,
    'value': value,
    if (unit != null) 'unit': unit,
  };
}

/// Structured Meeting Information Retrieval (IR) payload.
@immutable
class NativeMeetingIrRecord {
  const NativeMeetingIrRecord({
    required this.decisions,
    required this.actionItems,
    required this.metrics,
    this.summaryText = '',
  });

  final List<NativeDecisionRecord> decisions;
  final List<NativeActionItemRecord> actionItems;
  final List<NativeMetricRecord> metrics;
  final String summaryText;

  Map<String, Object?> toMap() => {
    'decisions': decisions.map((d) => d.toMap()).toList(growable: false),
    'actionItems': actionItems.map((a) => a.toMap()).toList(growable: false),
    'metrics': metrics.map((m) => m.toMap()).toList(growable: false),
    'summaryText': summaryText,
  };
}

/// Thrown when a caller attempts to invoke on-device intelligence without the required pro entitlement.
class MindEntitlementRequiredException implements Exception {
  const MindEntitlementRequiredException([this.message = 'Pro entitlement required for on-device Mind intelligence.']);
  final String message;

  @override
  String toString() => 'MindEntitlementRequiredException: $message';
}

/// Abstract Flutter plugin seam over native Rust FFI inference (#1638).
///
/// Follows the Cactus / flutter_gemma pattern: thin Dart API over native Rust FFI,
/// zero inference logic in Dart. All heavy operations execute off-main-isolate.
abstract interface class MindNativeSeam {
  /// Creates an instance of [MindNativeSeam] bound to platform execution.
  ///
  /// When [isEntitled] is false, operations immediately fail with [MindEntitlementRequiredException].
  factory MindNativeSeam.create({bool isEntitled}) = impl.MindNativeSeamImpl;

  /// Current residency/load status of [modelId].
  Future<MindModelStatus> getModelStatus(String modelId);

  /// Emits real-time asset download progress for [modelId].
  Stream<MindDownloadProgress> watchDownloadProgress(String modelId);

  /// Transcribes raw PCM audio bytes on background native worker threads.
  Future<List<NativeTranscriptSegment>> transcribe({
    required List<int> audioBytes,
    String? languageHint,
  });

  /// Extracts structured Meeting IR (decisions, action items, metrics) from meeting transcript.
  Future<NativeMeetingIrRecord> extractMeeting({
    required String transcript,
  });

  /// Generates formal Minutes of Meeting (MoM) from structured IR with optional streaming callback.
  Future<String> generateMom({
    required NativeMeetingIrRecord ir,
    void Function(String chunk)? onToken,
  });

  /// Streaming token generator for interactive chat or summarization surfaces.
  Stream<String> generateStreaming({
    required String prompt,
    String? systemPrompt,
  });
}
