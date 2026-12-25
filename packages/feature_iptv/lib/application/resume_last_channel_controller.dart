import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:platform_channels/platform_channels.dart';

import 'providers/iptv_providers.dart';
import 'providers/last_channel_provider.dart';

enum ResumeStatus { idle, noTarget, tuning, done, failed }

final resumeLookupTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 10),
);

/// Upper bound on the resume tune itself. A stream that never opens must not
/// hold the TV resume splash, and with it the D-pad, indefinitely (#2157).
final resumeTuneTimeoutProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 15),
);

final playChannelDelegateProvider =
    Provider<Future<void> Function(IPTVChannel)>((ref) {
      return (channel) =>
          ref.read(iptvStreamingServiceProvider).playChannel(channel);
    });

class ResumeLastChannelController extends StateNotifier<ResumeStatus> {
  ResumeLastChannelController(this._ref) : super(ResumeStatus.idle);

  final Ref _ref;
  bool _attempted = false;
  bool _skipped = false;

  /// Rules out an automatic resume because the viewer has already chosen what
  /// to watch. Without this, backing out of that channel would start one.
  void skip() {
    _attempted = true;
    _skipped = true;
    state = ResumeStatus.noTarget;
  }

  Future<void> attemptResume() async {
    if (_attempted) return;
    _attempted = true;

    try {
      final target = await _ref
          .read(resumeChannelProvider.future)
          .timeout(_ref.read(resumeLookupTimeoutProvider));
      if (_skipped) return;
      if (target == null) {
        state = ResumeStatus.noTarget;
        return;
      }

      state = ResumeStatus.tuning;
      await _ref
          .read(playChannelDelegateProvider)(target)
          .timeout(_ref.read(resumeTuneTimeoutProvider));
      if (mounted && !_skipped) state = ResumeStatus.done;
    } catch (_) {
      if (mounted && !_skipped) state = ResumeStatus.failed;
    }
  }
}

final resumeLastChannelControllerProvider =
    StateNotifierProvider<ResumeLastChannelController, ResumeStatus>(
      (ref) => ResumeLastChannelController(ref),
    );
