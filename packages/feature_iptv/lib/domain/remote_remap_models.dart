import 'package:core_ui/core_ui.dart';

/// Remappable actions in the TV IPTV experience (#1620).
enum TvRemapAction {
  channelUp,
  channelDown,
  toggleFavorite,
  togglePip,
  openGuide,
  openQuickSearch,
  toggleMute,
  showInfo,
  toggleSubtitles,
  cycleAspectRatio,
  openMultiView,
  none;

  String get displayName {
    return switch (this) {
      TvRemapAction.channelUp => 'Next Channel',
      TvRemapAction.channelDown => 'Previous Channel',
      TvRemapAction.toggleFavorite => 'Toggle Favorite',
      TvRemapAction.togglePip => 'Picture-in-Picture (PiP)',
      TvRemapAction.openGuide => 'Open TV Guide / EPG',
      TvRemapAction.openQuickSearch => 'Quick Search',
      TvRemapAction.toggleMute => 'Mute / Unmute',
      TvRemapAction.showInfo => 'Channel Info / Actions',
      TvRemapAction.toggleSubtitles => 'Toggle Subtitles',
      TvRemapAction.cycleAspectRatio => 'Cycle Aspect Ratio',
      TvRemapAction.openMultiView => 'Open MultiView',
      TvRemapAction.none => 'Unassigned',
    };
  }

  String get description {
    return switch (this) {
      TvRemapAction.channelUp =>
        'Jump immediately to the next live channel in list order',
      TvRemapAction.channelDown =>
        'Jump immediately to the previous live channel in list order',
      TvRemapAction.toggleFavorite =>
        'Add or remove the active channel from Favorites',
      TvRemapAction.togglePip =>
        'Toggle Picture-in-Picture mode for the active player',
      TvRemapAction.openGuide =>
        'Open the full-screen horizontal EPG timeline guide',
      TvRemapAction.openQuickSearch =>
        'Trigger the search input to jump across live channels',
      TvRemapAction.toggleMute =>
        'Mute or unmute current audio output',
      TvRemapAction.showInfo =>
        'Display channel info banner, audio/video specs and quick actions',
      TvRemapAction.toggleSubtitles =>
        'Cycle through available subtitle / closed-caption tracks',
      TvRemapAction.cycleAspectRatio =>
        'Cycle aspect ratio between Fit, Fill, Stretch, and 16:9',
      TvRemapAction.openMultiView =>
        'Open MultiView split-screen stage',
      TvRemapAction.none =>
        'Do nothing when this key or long-press is pressed',
    };
  }
}

/// Represents an input trigger (a physical key + short/long press distinction).
class TvInputTrigger {
  const TvInputTrigger({
    required this.key,
    this.isLongPress = false,
  });

  factory TvInputTrigger.fromIdentifier(String id) {
    final parts = id.split(':');
    final keyName = parts[0];
    final isLong = parts.length > 1 && parts[1] == 'long';
    final key = TvInputKey.values.firstWhere(
      (k) => k.name == keyName,
      orElse: () => TvInputKey.select,
    );
    return TvInputTrigger(key: key, isLongPress: isLong);
  }

  final TvInputKey key;
  final bool isLongPress;

  String get identifier => '${key.name}:${isLongPress ? "long" : "short"}';

  String get displayName {
    final prefix = isLongPress ? 'Long-press ' : '';
    final name = switch (key) {
      TvInputKey.red => 'Red Button',
      TvInputKey.green => 'Green Button',
      TvInputKey.yellow => 'Yellow Button',
      TvInputKey.blue => 'Blue Button',
      TvInputKey.channelUp => 'Channel Up (+)',
      TvInputKey.channelDown => 'Channel Down (-)',
      TvInputKey.select => 'OK / Select',
      TvInputKey.menu => 'Menu Button',
      TvInputKey.playPause => 'Play / Pause',
      TvInputKey.fastForward => 'Fast Forward',
      TvInputKey.rewind => 'Rewind',
      TvInputKey.guide => 'Guide / EPG',
      TvInputKey.info => 'Info',
      TvInputKey.captions => 'Subtitles / CC',
      TvInputKey.voiceSearch => 'Voice Search',
      TvInputKey.back => 'Back (System Reserved)',
      TvInputKey.home => 'Home (System Reserved)',
      _ => key.name,
    };
    return '$prefix$name';
  }

  /// Whether this trigger can be safely and legally remapped.
  /// System reserved keys (back, home) and directional navigation cannot be remapped.
  bool get isRemappable => key.isRemappable;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TvInputTrigger &&
          runtimeType == other.runtimeType &&
          key == other.key &&
          isLongPress == other.isLongPress;

  @override
  int get hashCode => Object.hash(key, isLongPress);
}

/// A persisted device remapping profile (#1620).
class TvRemapProfile {
  const TvRemapProfile({
    this.profileId = 'default',
    this.mappings = const {},
  });

  factory TvRemapProfile.fromJson(Map<String, dynamic> json) {
    final profileId = json['profileId'] as String? ?? 'default';
    final rawMappings = json['mappings'] as Map<String, dynamic>? ?? {};
    final mappings = <TvInputTrigger, TvRemapAction>{};
    for (final entry in rawMappings.entries) {
      try {
        final trigger = TvInputTrigger.fromIdentifier(entry.key);
        final actionName = entry.value as String;
        final action = TvRemapAction.values.firstWhere(
          (a) => a.name == actionName,
          orElse: () => TvRemapAction.none,
        );
        if (trigger.isRemappable && action != TvRemapAction.none) {
          mappings[trigger] = action;
        }
      } catch (_) {}
    }
    return TvRemapProfile(profileId: profileId, mappings: mappings);
  }

  final String profileId;
  final Map<TvInputTrigger, TvRemapAction> mappings;

  static const List<TvInputTrigger> standardTriggers = [
    TvInputTrigger(key: TvInputKey.red),
    TvInputTrigger(key: TvInputKey.green),
    TvInputTrigger(key: TvInputKey.yellow),
    TvInputTrigger(key: TvInputKey.blue),
    TvInputTrigger(key: TvInputKey.channelUp),
    TvInputTrigger(key: TvInputKey.channelDown),
    TvInputTrigger(key: TvInputKey.select, isLongPress: true),
    TvInputTrigger(key: TvInputKey.guide),
    TvInputTrigger(key: TvInputKey.info),
    TvInputTrigger(key: TvInputKey.captions),
    TvInputTrigger(key: TvInputKey.playPause, isLongPress: true),
    TvInputTrigger(key: TvInputKey.menu, isLongPress: true),
  ];

  static Map<TvInputTrigger, TvRemapAction> get defaultMappings => {
        const TvInputTrigger(key: TvInputKey.channelUp): TvRemapAction.channelUp,
        const TvInputTrigger(key: TvInputKey.channelDown):
            TvRemapAction.channelDown,
        const TvInputTrigger(key: TvInputKey.red): TvRemapAction.toggleFavorite,
        const TvInputTrigger(key: TvInputKey.green): TvRemapAction.openGuide,
        const TvInputTrigger(key: TvInputKey.yellow): TvRemapAction.togglePip,
        const TvInputTrigger(key: TvInputKey.blue):
            TvRemapAction.cycleAspectRatio,
        const TvInputTrigger(key: TvInputKey.select, isLongPress: true):
            TvRemapAction.showInfo,
        const TvInputTrigger(key: TvInputKey.guide): TvRemapAction.openGuide,
        const TvInputTrigger(key: TvInputKey.info): TvRemapAction.showInfo,
        const TvInputTrigger(key: TvInputKey.captions):
            TvRemapAction.toggleSubtitles,
      };

  TvRemapAction getAction(TvInputTrigger trigger) {
    if (!trigger.isRemappable) {
      return TvRemapAction.none;
    }
    return mappings[trigger] ?? defaultMappings[trigger] ?? TvRemapAction.none;
  }

  TvRemapProfile withRemap(TvInputTrigger trigger, TvRemapAction action) {
    if (!trigger.isRemappable) {
      throw ArgumentError(
        'Cannot remap system-reserved or navigation key: ${trigger.key}',
      );
    }
    final next = Map<TvInputTrigger, TvRemapAction>.from(mappings);
    if (action == TvRemapAction.none) {
      next.remove(trigger);
    } else {
      next[trigger] = action;
    }
    return TvRemapProfile(profileId: profileId, mappings: next);
  }

  Map<String, dynamic> toJson() => {
        'profileId': profileId,
        'mappings': {
          for (final entry in mappings.entries)
            entry.key.identifier: entry.value.name,
        },
      };
}
