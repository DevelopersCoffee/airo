import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../application/content_load_tracker.dart';
import '../../application/providers/iptv_providers.dart';
import 'labeled_loading_indicator.dart';

/// Rebuilds with the live channel-library progress. [builder] gets a plain
/// [fallbackLabel] status while there is nothing more specific to report.
class ChannelLoadProgressBuilder extends ConsumerWidget {
  const ChannelLoadProgressBuilder({
    super.key,
    required this.fallbackLabel,
    this.builder = _indicator,
  });

  final String fallbackLabel;
  final Widget Function(ContentLoadProgress progress) builder;

  static Widget _indicator(ContentLoadProgress progress) =>
      LabeledLoadingIndicator(
        label: progress.label,
        progressText: progress.detail,
        progress: progress.fraction,
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return ValueListenableBuilder(
      valueListenable: ref.watch(channelLoadTrackerProvider),
      builder: (_, progress, _) =>
          builder(progress ?? ContentLoadProgress(label: fallbackLabel)),
    );
  }
}
