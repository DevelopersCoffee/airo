import 'package:feature_iptv/application/content_load_tracker.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a known size reports a percentage', () {
    final progress = ContentLoadProgress.download(
      label: 'Downloading playlist...',
      receivedBytes: 450,
      totalBytes: 1000,
    );
    expect(progress.detail, '45%');
    expect(progress.fraction, 0.45);
  });

  test('an unknown or wrong size reports the amount, never a percentage', () {
    for (final total in [null, -1, 0, 1024]) {
      final progress = ContentLoadProgress.download(
        label: 'Downloading playlist...',
        receivedBytes: 3 * 1024 * 1024,
        totalBytes: total,
      );
      expect(progress.detail, '3.0 MB');
      expect(progress.fraction, isNull);
    }
  });

  test('an older load can neither overwrite nor clear a newer one', () {
    final tracker = ContentLoadTracker();
    final older = tracker.begin()
      ..report(const ContentLoadProgress(label: 'older'));
    final newer = tracker.begin()
      ..report(const ContentLoadProgress(label: 'newer'));

    older.report(const ContentLoadProgress(label: 'older again'));
    older.end();
    expect(tracker.value?.label, 'newer');

    newer.end();
    expect(tracker.value, isNull);
  });

  test('a load that outlives the tracker is ignored', () {
    final tracker = ContentLoadTracker();
    final load = tracker.begin();
    tracker.dispose();
    load.report(const ContentLoadProgress(label: 'late'));
    load.end();
  });
}
