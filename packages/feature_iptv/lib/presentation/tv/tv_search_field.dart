import 'package:core_ui/core_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Search box for a D-pad remote.
///
/// A bare [TextField] is a trap on TV: it opens the keyboard as soon as focus
/// passes over it, keeps every arrow key for its caret, and takes focus back
/// after submit, which reopens the keyboard. Here the box is one ordinary
/// focus stop. OK starts typing; submitting, or Down once the keyboard is
/// closed, moves on to the results.
class TvSearchField extends StatefulWidget {
  const TvSearchField({
    super.key,
    required this.controller,
    required this.label,
    required this.hint,
    required this.onChanged,
    required this.onMoveToResults,
    this.fieldKey,
    this.clearKey,
    this.autofocus = false,
    this.compact = false,
  });

  final TextEditingController controller;
  final String label;
  final String hint;

  /// Also called with an empty string when the text is cleared.
  final ValueChanged<String> onChanged;

  /// Focuses the first result. Completes with false when there is none, and
  /// focus then stays on the box.
  final Future<bool> Function() onMoveToResults;

  final Key? fieldKey;
  final Key? clearKey;
  final bool autofocus;

  /// A shorter box without the floating label, for use beside other content.
  final bool compact;

  @override
  State<TvSearchField> createState() => _TvSearchFieldState();
}

class _TvSearchFieldState extends State<TvSearchField> {
  final _boxFocus = FocusNode(debugLabel: 'TV search box');
  // Reached only through OK on the box, never by D-pad traversal.
  final _textFocus = FocusNode(
    debugLabel: 'TV search text',
    skipTraversal: true,
  );

  @override
  void dispose() {
    _boxFocus.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  void _startTyping() {
    if (_textFocus.hasPrimaryFocus) {
      // Keyboard was closed with Back; focus is already here.
      SystemChannels.textInput.invokeMethod<void>('TextInput.show');
      return;
    }
    _textFocus.requestFocus();
  }

  Future<void> _moveToResults() async {
    // Leaving the text closes the keyboard.
    _boxFocus.requestFocus();
    await widget.onMoveToResults();
  }

  void _clear() {
    widget.controller.clear();
    widget.onChanged('');
    // The clear button is about to disappear along with the text.
    _boxFocus.requestFocus();
  }

  KeyEventResult _handleTextKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    switch (event.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _moveToResults();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
        _boxFocus.requestFocus();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: widget.controller,
      builder: (context, value, _) => Row(
        children: [
          Expanded(
            child: TvFocusable(
              focusNode: _boxFocus,
              autofocus: widget.autofocus,
              onSelect: _startTyping,
              semanticLabel: value.text.isEmpty
                  ? widget.label
                  : '${widget.label}, ${value.text}',
              semanticHint: 'Press OK to type',
              borderRadius: AiroSpacing.radiusMd,
              showScaleEffect: false,
              descendantsAreFocusable: true,
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: _handleTextKey,
                child: TextField(
                  key: widget.fieldKey,
                  controller: widget.controller,
                  focusNode: _textFocus,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    labelText: widget.compact ? null : widget.label,
                    isDense: widget.compact,
                    hintText: widget.hint,
                    prefixIcon: const Icon(Icons.search),
                    prefixIconConstraints: widget.compact
                        ? const BoxConstraints(minWidth: 40, minHeight: 40)
                        : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(AiroSpacing.radiusMd),
                    ),
                  ),
                  onChanged: widget.onChanged,
                  // Replaces the default unfocus, which would hand focus back
                  // to this field on the next arrow press.
                  onEditingComplete: () {},
                  onSubmitted: (_) => _moveToResults(),
                ),
              ),
            ),
          ),
          if (value.text.isNotEmpty) ...[
            const SizedBox(width: AiroSpacing.md),
            TvFocusable(
              key: widget.clearKey,
              onSelect: _clear,
              semanticLabel: 'Clear search',
              semanticButton: true,
              borderRadius: AiroSpacing.radiusMd,
              child: OutlinedButton.icon(
                onPressed: _clear,
                icon: const Icon(Icons.close),
                label: const Text('Clear'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
