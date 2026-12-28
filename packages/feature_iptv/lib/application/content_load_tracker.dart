import 'package:flutter/foundation.dart';
import 'package:platform_channels/platform_channels.dart';

/// What is loading right now and how far along it is.
@immutable
class ContentLoadProgress {
  const ContentLoadProgress({required this.label, this.detail, this.fraction});

  /// Builds the status for a file download from its byte counts. A server
  /// that does not announce a size gets the amount received, never a made-up
  /// percentage.
  factory ContentLoadProgress.download({
    required String label,
    required int receivedBytes,
    int? totalBytes,
  }) {
    if (totalBytes != null && totalBytes > 0 && receivedBytes <= totalBytes) {
      return ContentLoadProgress(
        label: label,
        detail: '${receivedBytes * 100 ~/ totalBytes}%',
        fraction: receivedBytes / totalBytes,
      );
    }
    return ContentLoadProgress(
      label: label,
      detail: receivedBytes > 0 ? _megabytes(receivedBytes) : null,
    );
  }

  factory ContentLoadProgress.playlist(
    ImportProgress progress, {
    required String position,
  }) {
    if (progress.stage != ImportStage.download) {
      return ContentLoadProgress(label: 'Reading playlist$position...');
    }
    return ContentLoadProgress.download(
      label: 'Downloading playlist$position...',
      receivedBytes: progress.receivedBytes ?? 0,
      totalBytes: progress.totalBytes,
    );
  }

  /// ` 2 of 5` for one of several items, empty for a single one.
  static String position(int index, int count) =>
      count > 1 ? ' ${index + 1} of $count' : '';

  final String label;

  /// Percentage or amount downloaded; null when neither is known.
  final String? detail;

  /// `0..1` when the total is known.
  final double? fraction;

  static String _megabytes(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';

  @override
  bool operator ==(Object other) =>
      other is ContentLoadProgress &&
      other.label == label &&
      other.detail == detail;

  @override
  int get hashCode => Object.hash(label, detail);
}

/// Holds the progress of the newest load, or null when nothing is loading.
///
/// Loads can overlap (Retry while a slow load is still running). Each one
/// reports through its own [ContentLoad], and an older load can neither
/// overwrite nor clear the newest one's progress.
class ContentLoadTracker extends ValueNotifier<ContentLoadProgress?> {
  ContentLoadTracker() : super(null);

  ContentLoad? _current;
  var _disposed = false;

  ContentLoad begin() => _current = ContentLoad._(this);

  void _set(ContentLoad load, ContentLoadProgress? progress) {
    if (_disposed || !identical(load, _current)) return;
    value = progress;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ContentLoad {
  ContentLoad._(this._tracker);

  final ContentLoadTracker _tracker;

  void report(ContentLoadProgress progress) => _tracker._set(this, progress);

  void end() => _tracker._set(this, null);
}
