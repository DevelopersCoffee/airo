import 'package:core_native/core_native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('MindNativeSeam', () {
    test('model status reports status asynchronously', () async {
      final seam = MindNativeSeam.create();
      final status = await seam.getModelStatus('gemma3_1b_q4');
      expect(status, MindModelStatus.ready);

      final unloaded = await seam.getModelStatus('');
      expect(unloaded, MindModelStatus.unloaded);
    });

    test('watchDownloadProgress emits download progress sequence', () async {
      final seam = MindNativeSeam.create();
      final progressList = await seam.watchDownloadProgress('gemma3_1b_q4').toList();

      expect(progressList, isNotEmpty);
      expect(progressList.last.progress, 1.0);
      expect(progressList.last.bytesDownloaded, progressList.last.totalBytes);
      expect(progressList.first.toMap(), containsPair('progress', 0.25));
    });

    test('transcribe audio returns speech transcript segments', () async {
      final seam = MindNativeSeam.create();
      final segments = await seam.transcribe(
        audioBytes: [0, 1, 2, 3, 4],
        languageHint: 'en',
      );

      expect(segments.length, 2);
      expect(segments[0].id, 'seg_001');
      expect(segments[0].text, contains('Welcome everyone'));
      expect(segments[0].speaker, 'Speaker 1');
      expect(segments[1].confidence, 0.95);
      expect(segments[0].toMap(), containsPair('id', 'seg_001'));
    });

    test('extractMeeting extracts structured decisions, actions, and metrics', () async {
      final seam = MindNativeSeam.create();
      final ir = await seam.extractMeeting(
        transcript: 'Speaker 1: Welcome. Speaker 2: Let us prioritize benchmark harness.',
      );

      expect(ir.decisions, isNotEmpty);
      expect(ir.decisions.first.statement, contains('benchmark harness'));
      expect(ir.decisions.first.status, 'agreed');
      expect(ir.actionItems, isNotEmpty);
      expect(ir.actionItems.first.owner, 'Alex');
      expect(ir.metrics, isNotEmpty);
      expect(ir.metrics.first.unit, 'tok/s');
      expect(ir.summaryText, isNotEmpty);

      final map = ir.toMap();
      expect(map['decisions'], isNotEmpty);
      expect(map['actionItems'], isNotEmpty);
    });

    test('generateMom formats minutes and triggers streaming onToken callback', () async {
      final seam = MindNativeSeam.create();
      final ir = await seam.extractMeeting(transcript: 'Meeting transcript here');

      final chunks = <String>[];
      final mom = await seam.generateMom(
        ir: ir,
        onToken: chunks.add,
      );

      expect(mom, contains('# Minutes of Meeting'));
      expect(mom, contains('Key Decisions'));
      expect(mom, contains('Action Items'));
      expect(chunks, isNotEmpty);
      expect(chunks.join(), mom);
    });

    test('generateStreaming emits stream of text chunks', () async {
      final seam = MindNativeSeam.create();
      final tokens = await seam.generateStreaming(prompt: 'Summarize').toList();

      expect(tokens, isNotEmpty);
      expect(tokens.join(), contains('meeting decisions have been recorded'));
    });

    test('entitlement gating throws MindEntitlementRequiredException when not entitled', () async {
      final unentitledSeam = MindNativeSeam.create(isEntitled: false);

      expect(
        () => unentitledSeam.getModelStatus('gemma3_1b_q4'),
        throwsA(isA<MindEntitlementRequiredException>()),
      );
      expect(
        () => unentitledSeam.watchDownloadProgress('gemma3_1b_q4'),
        throwsA(isA<MindEntitlementRequiredException>()),
      );
      expect(
        () => unentitledSeam.transcribe(audioBytes: [1, 2, 3]),
        throwsA(isA<MindEntitlementRequiredException>()),
      );
      expect(
        () => unentitledSeam.extractMeeting(transcript: 'test transcript'),
        throwsA(isA<MindEntitlementRequiredException>()),
      );
      expect(
        () => unentitledSeam.generateStreaming(prompt: 'test'),
        throwsA(isA<MindEntitlementRequiredException>()),
      );
    });
  });
}
