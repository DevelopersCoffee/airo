import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Keeps a growing list at its end without jumping.
///
/// While [following] is true, new content moves the scroll offset during the
/// same layout pass, so no frame shows the old position. Scrolling up stops
/// following; reaching the end again resumes it.
class StickToBottomScrollController extends ScrollController {
  StickToBottomScrollController({bool following = true})
    : following = ValueNotifier<bool>(following);

  final ValueNotifier<bool> following;

  static const _endTolerance = 32.0;

  /// Give this to a [NotificationListener] around the list.
  bool handleNotification(ScrollNotification notification) {
    if (notification.depth != 0 || notification.metrics.axis != Axis.vertical) {
      return false;
    }
    final userStarted =
        notification is ScrollStartNotification &&
        notification.dragDetails != null;
    // `forward` means towards older messages, which also covers a mouse wheel.
    final userLeaving =
        notification is UserScrollNotification &&
        notification.direction == ScrollDirection.forward;
    if (userStarted || userLeaving) {
      _setFollowing(false);
    } else if (notification is ScrollEndNotification &&
        notification.metrics.extentAfter <= _endTolerance) {
      _setFollowing(true);
    }
    return false;
  }

  void _setFollowing(bool value) {
    // A resize can end a scroll during layout, when nothing may rebuild.
    if (SchedulerBinding.instance.schedulerPhase !=
        SchedulerPhase.persistentCallbacks) {
      following.value = value;
      return;
    }
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (hasClients) following.value = value;
    });
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _StickToBottomPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    following: following,
  );

  @override
  void dispose() {
    following.dispose();
    super.dispose();
  }
}

class _StickToBottomPosition extends ScrollPositionWithSingleContext {
  _StickToBottomPosition({
    required super.physics,
    required super.context,
    required this.following,
    super.oldPosition,
  });

  final ValueNotifier<bool> following;

  @override
  bool applyContentDimensions(double minScrollExtent, double maxScrollExtent) {
    final accepted = super.applyContentDimensions(
      minScrollExtent,
      maxScrollExtent,
    );
    if (!following.value ||
        activity is DrivenScrollActivity ||
        (pixels - maxScrollExtent).abs() < 0.5) {
      return accepted;
    }
    correctPixels(maxScrollExtent);
    return false;
  }
}
