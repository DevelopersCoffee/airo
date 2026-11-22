import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

/// Logical TV remote / D-pad input keys, mapped from raw [LogicalKeyboardKey]
/// events by [TvInputHandler.mapLogicalKeyToTvInput].
enum TvInputKey {
  up,
  down,
  left,
  right,
  select,
  back,
  playPause,
  fastForward,
  rewind,
  menu,
  voiceSearch,
  channelUp,
  channelDown,
  home,
  red,
  green,
  yellow,
  blue,
  info,
  guide,
  captions,
  num0,
  num1,
  num2,
  num3,
  num4,
  num5,
  num6,
  num7,
  num8,
  num9,
}

enum TvInputResult { handled, notHandled }

typedef TvInputCallback = TvInputResult Function(TvInputKey key);

extension TvInputKeyExtension on TvInputKey {
  /// Whether this key triggers focus movement.
  bool get isNavigationKey =>
      this == TvInputKey.up ||
      this == TvInputKey.down ||
      this == TvInputKey.left ||
      this == TvInputKey.right;

  /// Whether this key triggers playback control.
  bool get isMediaKey =>
      this == TvInputKey.playPause ||
      this == TvInputKey.fastForward ||
      this == TvInputKey.rewind;

  bool get isChannelKey =>
      this == TvInputKey.channelUp || this == TvInputKey.channelDown;

  /// Whether this key is a remote color button.
  bool get isColorKey =>
      this == TvInputKey.red ||
      this == TvInputKey.green ||
      this == TvInputKey.yellow ||
      this == TvInputKey.blue;

  /// System-reserved keys that must not conflict or be intercepted (#1620).
  bool get isSystemReservedKey =>
      this == TvInputKey.back || this == TvInputKey.home;

  /// Whether this key can be safely remapped by user preferences (#1620).
  bool get isRemappable =>
      !isSystemReservedKey && !isNavigationKey && !isDigitKey;

  /// Whether this key is a numeric digit (0-9).
  bool get isDigitKey =>
      this == TvInputKey.num0 ||
      this == TvInputKey.num1 ||
      this == TvInputKey.num2 ||
      this == TvInputKey.num3 ||
      this == TvInputKey.num4 ||
      this == TvInputKey.num5 ||
      this == TvInputKey.num6 ||
      this == TvInputKey.num7 ||
      this == TvInputKey.num8 ||
      this == TvInputKey.num9;

  /// Numeric value of this key (0-9), or null if not a digit.
  int? get digitValue {
    switch (this) {
      case TvInputKey.num0:
        return 0;
      case TvInputKey.num1:
        return 1;
      case TvInputKey.num2:
        return 2;
      case TvInputKey.num3:
        return 3;
      case TvInputKey.num4:
        return 4;
      case TvInputKey.num5:
        return 5;
      case TvInputKey.num6:
        return 6;
      case TvInputKey.num7:
        return 7;
      case TvInputKey.num8:
        return 8;
      case TvInputKey.num9:
        return 9;
      default:
        return null;
    }
  }

  /// Whether this key is Fire TV specific.
  bool get isFireTvKey =>
      this == TvInputKey.voiceSearch ||
      this == TvInputKey.channelUp ||
      this == TvInputKey.channelDown;
}

/// Captures raw key events under [child] and reports them as [TvInputKey]s.
/// Supports both short keypresses and long-press actions (#1620).
class TvInputHandler extends StatefulWidget {
  final Widget child;
  final TvInputCallback? onInput;
  final TvInputCallback? onLongPressInput;
  final Duration longPressDuration;
  final Set<TvInputKey>? longPressKeys;
  final bool enabled;

  const TvInputHandler({
    super.key,
    required this.child,
    this.onInput,
    this.onLongPressInput,
    this.longPressDuration = const Duration(milliseconds: 500),
    this.longPressKeys,
    this.enabled = true,
  });

  @override
  State<TvInputHandler> createState() => _TvInputHandlerState();

  static TvInputKey? mapLogicalKeyToTvInput(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowUp) return TvInputKey.up;
    if (key == LogicalKeyboardKey.arrowDown) return TvInputKey.down;
    if (key == LogicalKeyboardKey.arrowLeft) return TvInputKey.left;
    if (key == LogicalKeyboardKey.arrowRight) return TvInputKey.right;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      return TvInputKey.select;
    }
    if (key == LogicalKeyboardKey.escape ||
        key == LogicalKeyboardKey.goBack ||
        key == LogicalKeyboardKey.browserBack) {
      return TvInputKey.back;
    }
    if (key == LogicalKeyboardKey.mediaPlayPause ||
        key == LogicalKeyboardKey.space) {
      return TvInputKey.playPause;
    }
    if (key == LogicalKeyboardKey.mediaFastForward) {
      return TvInputKey.fastForward;
    }
    if (key == LogicalKeyboardKey.mediaRewind) return TvInputKey.rewind;
    if (key == LogicalKeyboardKey.channelUp ||
        key == LogicalKeyboardKey.pageUp) {
      return TvInputKey.channelUp;
    }
    if (key == LogicalKeyboardKey.channelDown ||
        key == LogicalKeyboardKey.pageDown) {
      return TvInputKey.channelDown;
    }
    if (key == LogicalKeyboardKey.contextMenu || key == LogicalKeyboardKey.f1) {
      return TvInputKey.menu;
    }
    if (key == LogicalKeyboardKey.browserSearch ||
        key == LogicalKeyboardKey.launchAssistant) {
      return TvInputKey.voiceSearch;
    }
    if (key == LogicalKeyboardKey.browserHome ||
        key == LogicalKeyboardKey.home) {
      return TvInputKey.home;
    }
    if (key == LogicalKeyboardKey.colorF0Red || key == LogicalKeyboardKey.f2) {
      return TvInputKey.red;
    }
    if (key == LogicalKeyboardKey.colorF1Green || key == LogicalKeyboardKey.f3) {
      return TvInputKey.green;
    }
    if (key == LogicalKeyboardKey.colorF2Yellow || key == LogicalKeyboardKey.f4) {
      return TvInputKey.yellow;
    }
    if (key == LogicalKeyboardKey.colorF3Blue || key == LogicalKeyboardKey.f5) {
      return TvInputKey.blue;
    }
    if (key == LogicalKeyboardKey.guide || key == LogicalKeyboardKey.f6) {
      return TvInputKey.guide;
    }
    if (key == LogicalKeyboardKey.info || key == LogicalKeyboardKey.f7) {
      return TvInputKey.info;
    }
    if (key == LogicalKeyboardKey.closedCaptionToggle ||
        key == LogicalKeyboardKey.f8) {
      return TvInputKey.captions;
    }
    if (key == LogicalKeyboardKey.digit0 ||
        key == LogicalKeyboardKey.numpad0) {
      return TvInputKey.num0;
    }
    if (key == LogicalKeyboardKey.digit1 ||
        key == LogicalKeyboardKey.numpad1) {
      return TvInputKey.num1;
    }
    if (key == LogicalKeyboardKey.digit2 ||
        key == LogicalKeyboardKey.numpad2) {
      return TvInputKey.num2;
    }
    if (key == LogicalKeyboardKey.digit3 ||
        key == LogicalKeyboardKey.numpad3) {
      return TvInputKey.num3;
    }
    if (key == LogicalKeyboardKey.digit4 ||
        key == LogicalKeyboardKey.numpad4) {
      return TvInputKey.num4;
    }
    if (key == LogicalKeyboardKey.digit5 ||
        key == LogicalKeyboardKey.numpad5) {
      return TvInputKey.num5;
    }
    if (key == LogicalKeyboardKey.digit6 ||
        key == LogicalKeyboardKey.numpad6) {
      return TvInputKey.num6;
    }
    if (key == LogicalKeyboardKey.digit7 ||
        key == LogicalKeyboardKey.numpad7) {
      return TvInputKey.num7;
    }
    if (key == LogicalKeyboardKey.digit8 ||
        key == LogicalKeyboardKey.numpad8) {
      return TvInputKey.num8;
    }
    if (key == LogicalKeyboardKey.digit9 ||
        key == LogicalKeyboardKey.numpad9) {
      return TvInputKey.num9;
    }
    return null;
  }

  /// Whether a logical key maps to a recognized TV input.
  static bool isTvNavigationKey(LogicalKeyboardKey key) {
    return mapLogicalKeyToTvInput(key) != null;
  }
}

class _TvInputHandlerState extends State<TvInputHandler> {
  late final FocusNode _focusNode;
  Timer? _longPressTimer;
  TvInputKey? _pendingLongPressKey;
  bool _longPressFired = false;

  @override
  void initState() {
    super.initState();
    _focusNode = FocusNode()..skipTraversal = true;
  }

  @override
  void dispose() {
    _longPressTimer?.cancel();
    _focusNode.dispose();
    super.dispose();
  }

  bool _isEligibleForLongPress(TvInputKey key) {
    if (widget.onLongPressInput == null) return false;
    if (key.isNavigationKey || key.isSystemReservedKey) return false;
    final keys = widget.longPressKeys;
    if (keys != null) return keys.contains(key);
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return Focus(
      focusNode: _focusNode,
      canRequestFocus: false,
      onKeyEvent: _handleKeyEvent,
      child: widget.child,
    );
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    final key = TvInputHandler.mapLogicalKeyToTvInput(event.logicalKey);
    if (key == null) return KeyEventResult.ignored;

    if (event is KeyDownEvent) {
      if (_isEligibleForLongPress(key)) {
        _longPressTimer?.cancel();
        _longPressFired = false;
        _pendingLongPressKey = key;
        _longPressTimer = Timer(widget.longPressDuration, () {
          _longPressTimer = null;
          if (_pendingLongPressKey == key) {
            _longPressFired = true;
            widget.onLongPressInput?.call(key);
          }
        });
        return KeyEventResult.handled;
      }

      return widget.onInput?.call(key) == TvInputResult.handled
          ? KeyEventResult.handled
          : KeyEventResult.ignored;
    } else if (event is KeyUpEvent) {
      if (_pendingLongPressKey == key) {
        final wasLongPressFired = _longPressFired;
        final wasTimerPending = _longPressTimer != null;
        _longPressTimer?.cancel();
        _longPressTimer = null;
        _pendingLongPressKey = null;
        _longPressFired = false;

        if (wasLongPressFired) {
          return KeyEventResult.handled;
        } else if (wasTimerPending) {
          return widget.onInput?.call(key) == TvInputResult.handled
              ? KeyEventResult.handled
              : KeyEventResult.ignored;
        }
      }
    }

    return KeyEventResult.ignored;
  }
}

/// The AiroTV D-pad design's single reviewed focus token set
/// (issues/02-focus-tokens-reduced-motion.md): 2.5lp border, 1.04 scale,
/// a 5lp ring at 20% opacity, 120ms motion. Every TvFocusable consumes
/// these -- there is no per-screen override of the numeric values.
class TvFocusConstants {
  TvFocusConstants._();

  static const double focusBorderWidth = 2.5;
  static const double focusBorderRadius = 8.0;
  static const Duration focusAnimationDuration = Duration(milliseconds: 120);
  static const double focusScaleFactor = 1.04;
  static const double focusGlowSpread = 5.0;
  static const double focusGlowOpacity = 0.20;
}

/// A focusable wrapper for TV/D-pad navigation: draws a focus ring + glow,
/// optionally scales on focus, announces semantics, and maps the remote's
/// select/enter key to [onSelect].
class TvFocusable extends StatefulWidget {
  final Widget child;
  final VoidCallback? onSelect;

  /// Externally-owned focus node, e.g. so a caller can drive focus
  /// programmatically. When omitted, [TvFocusable] creates and owns its own.
  final FocusNode? focusNode;

  /// Secondary action for this item — e.g. toggling a favorite or opening
  /// an options menu. Reachable via the remote's context-menu key or a
  /// long-press/right-click, without adding an extra focus stop to D-pad
  /// grid/list navigation.
  final VoidCallback? onSecondaryAction;
  final VoidCallback? onFocus;
  final VoidCallback? onUnfocus;
  final bool autofocus;
  final bool enabled;
  final Color? focusColor;
  final double borderRadius;
  final bool showScaleEffect;
  final bool showBorderEffect;
  final bool showGlowEffect;
  final String? semanticLabel;
  final String? semanticHint;
  final bool? semanticButton;
  final bool announceFocus;

  /// Whether descendants may hold focus of their own.
  ///
  /// Defaults to false so a Material child such as [IconButton] cannot add a
  /// second, invisible D-pad stop inside one visual target. Set it true when
  /// the child genuinely needs focus itself -- a [TextField] must be able to
  /// take focus or it can never receive typed input.
  final bool descendantsAreFocusable;

  const TvFocusable({
    super.key,
    required this.child,
    this.onSelect,
    this.focusNode,
    this.onSecondaryAction,
    this.onFocus,
    this.onUnfocus,
    this.autofocus = false,
    this.enabled = true,
    this.focusColor,
    this.borderRadius = TvFocusConstants.focusBorderRadius,
    this.showScaleEffect = true,
    this.showBorderEffect = true,
    this.showGlowEffect = true,
    this.semanticLabel,
    this.semanticHint,
    this.semanticButton,
    this.announceFocus = false,
    this.descendantsAreFocusable = false,
  });

  @override
  State<TvFocusable> createState() => _TvFocusableState();
}

class _TvFocusableState extends State<TvFocusable>
    with SingleTickerProviderStateMixin {
  late final FocusNode _focusNode;
  bool _ownsFocusNode = false;
  late final AnimationController _animationController;
  late final CurvedAnimation _focusCurve;
  late final Animation<double> _scaleAnimation;
  final ValueNotifier<bool> _isFocused = ValueNotifier<bool>(false);

  @override
  void initState() {
    super.initState();
    final providedNode = widget.focusNode;
    if (providedNode != null) {
      _focusNode = providedNode;
    } else {
      _focusNode = FocusNode();
      _ownsFocusNode = true;
    }
    _focusNode.addListener(_onFocusChange);
    _animationController = AnimationController(
      duration: TvFocusConstants.focusAnimationDuration,
      vsync: this,
    );
    _focusCurve = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOutCubic,
    );
    _scaleAnimation = Tween<double>(
      begin: 1,
      end: TvFocusConstants.focusScaleFactor,
    ).animate(_focusCurve);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    if (_ownsFocusNode) _focusNode.dispose();
    _focusCurve.dispose();
    _animationController.dispose();
    _isFocused.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    final hasFocus = _focusNode.hasFocus;
    if (hasFocus == _isFocused.value) return;
    _isFocused.value = hasFocus;
    if (hasFocus) {
      _animationController.forward();
      widget.onFocus?.call();
      if (widget.announceFocus && widget.semanticLabel != null) {
        // ignore: deprecated_member_use
        SemanticsService.announce(widget.semanticLabel!, TextDirection.ltr);
      }
      // D-pad traversal moves focus one element at a time regardless of
      // whether that element is on-screen. Without this, a long list (e.g.
      // a 12000-channel grid) leaves the user pressing "down" against an
      // invisible focus target — it looks like navigation desynced from
      // the remote. Every TvFocusable self-scrolls into view instead of
      // requiring each screen to wire this up individually.
      //
      // Minimal-scroll only: an already-visible item must not move.
      // Center-aligning here shifted the list under every focus change,
      // which read as the D-pad skipping alternate rows.
      //
      // This used to fire keepVisibleAtEnd immediately followed by
      // keepVisibleAtStart on every focus change. Both calls are animated
      // (non-zero duration), so the second call's own-visibility check ran
      // against the pre-animation scroll offset -- the first call hadn't
      // moved `.pixels` yet -- and its animateTo then replaced the first
      // one outright. The net motion was whatever keepVisibleAtStart alone
      // decided, which over-scrolls past the target compared to a single
      // keepVisibleAtEnd call when the item enters from below. That read
      // as the D-pad skipping an item on every move -- the same symptom
      // the comment above already named, just reintroduced by calling
      // both instead of one.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final renderObject = context.findRenderObject();
        if (renderObject == null) return;
        Scrollable.ensureVisible(
          context,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          duration: TvFocusConstants.focusAnimationDuration,
          curve: Curves.easeOutCubic,
        );
      });
    } else {
      _animationController.reverse();
      widget.onUnfocus?.call();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final key = TvInputHandler.mapLogicalKeyToTvInput(event.logicalKey);
    if (key == TvInputKey.select && widget.onSelect != null) {
      _handleSelect();
      return KeyEventResult.handled;
    }
    if (key == TvInputKey.menu && widget.onSecondaryAction != null) {
      widget.onSecondaryAction!.call();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _handlePointerEnter(PointerEnterEvent _) {
    if (!_focusNode.hasFocus && _focusNode.canRequestFocus) {
      _focusNode.requestFocus();
    }
  }

  void _handleSelect() {
    if (!widget.enabled) return;
    widget.onSelect?.call();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final focusColor =
        widget.focusColor ?? Theme.of(context).colorScheme.primary;
    final isButton = widget.semanticButton ?? widget.onSelect != null;
    // OS-level reduced-motion (System Settings > Accessibility): scale and
    // list auto-scroll become instantaneous, but the border/glow stays --
    // focus must remain visible with motion disabled
    // (issues/02-focus-tokens-reduced-motion.md).
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    _animationController.duration = reduceMotion
        ? Duration.zero
        : TvFocusConstants.focusAnimationDuration;

    Widget result = Actions(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            _handleSelect();
            return null;
          },
        ),
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: widget.autofocus,
        onKeyEvent: _handleKeyEvent,
        child: ValueListenableBuilder<bool>(
          valueListenable: _isFocused,
          // TvFocusable is the single D-pad stop for this control. Material
          // children such as IconButton, ChoiceChip, and FilledButton own
          // their own Focus widgets; leaving those enabled creates a second
          // invisible stop inside the same visual target. Children that must
          // hold focus to work at all (text fields) opt out.
          child: ExcludeFocus(
            excluding: !widget.descendantsAreFocusable,
            child: widget.child,
          ),
          builder: (context, isFocused, child) {
            final decoration = isFocused && widget.showBorderEffect
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(widget.borderRadius),
                    border: Border.all(
                      color: focusColor,
                      width: TvFocusConstants.focusBorderWidth,
                    ),
                    boxShadow: widget.showGlowEffect
                        ? [
                            BoxShadow(
                              color: focusColor.withValues(
                                alpha: TvFocusConstants.focusGlowOpacity,
                              ),
                              spreadRadius: TvFocusConstants.focusGlowSpread,
                            ),
                          ]
                        : null,
                  )
                : const BoxDecoration();

            Widget focusEffect = AnimatedBuilder(
              animation: _scaleAnimation,
              child: child,
              builder: (context, child) {
                return Transform.scale(
                  scale: widget.showScaleEffect && !reduceMotion
                      ? _scaleAnimation.value
                      : 1,
                  child: DecoratedBox(
                    // Foreground, not background: an opaque child (e.g. a
                    // filled Material chip) fully covers a background-painted
                    // border, leaving no visible focus ring. Painting on top
                    // guarantees the ring shows regardless of what the child
                    // draws underneath it.
                    position: DecorationPosition.foreground,
                    decoration: decoration,
                    child: child,
                  ),
                );
              },
            );

            if (widget.semanticLabel != null || isButton) {
              focusEffect = Semantics(
                label: widget.semanticLabel,
                hint: widget.semanticHint,
                button: isButton,
                enabled: widget.enabled,
                focused: isFocused,
                onTap: widget.onSelect,
                child: focusEffect,
              );
            }

            return focusEffect;
          },
        ),
      ),
    );
    return MouseRegion(
      cursor: widget.onSelect == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: _handlePointerEnter,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onSelect == null ? null : _handleSelect,
        onLongPress: widget.onSecondaryAction,
        onSecondaryTap: widget.onSecondaryAction,
        child: result,
      ),
    );
  }
}
