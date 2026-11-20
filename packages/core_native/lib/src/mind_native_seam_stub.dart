import 'dart:async';

import 'mind_native_seam.dart';

/// Web / stub implementation of [MindNativeSeam].
///
/// On web platforms, native FFI inference is unavailable. Calls fail gracefully
/// or throw [UnsupportedError] without breaking compilation or web release builds (#1638).
class MindNativeSeamImpl implements MindNativeSeam {
  MindNativeSeamImpl({this.isEntitled = true});

  final bool isEntitled;

  @override
  Future<MindModelStatus> getModelStatus(String modelId) async {
    return MindModelStatus.unloaded;
  }

  @override
  Stream<MindDownloadProgress> watchDownloadProgress(String modelId) {
    return const Stream<MindDownloadProgress>.empty();
  }

  @override
  Future<List<NativeTranscriptSegment>> transcribe({
    required List<int> audioBytes,
    String? languageHint,
  }) async {
    throw UnsupportedError('On-device native speech transcription is unavailable on web.');
  }

  @override
  Future<NativeMeetingIrRecord> extractMeeting({
    required String transcript,
  }) async {
    throw UnsupportedError('On-device native meeting IR extraction is unavailable on web.');
  }

  @override
  Future<String> generateMom({
    required NativeMeetingIrRecord ir,
    void Function(String chunk)? onToken,
  }) async {
    throw UnsupportedError('On-device native MoM generation is unavailable on web.');
  }

  @override
  Stream<String> generateStreaming({
    required String prompt,
    String? systemPrompt,
  }) {
    throw UnsupportedError('On-device native streaming generation is unavailable on web.');
  }
}
