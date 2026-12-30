import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import 'chat_markdown.dart';

/// Text of one chat bubble.
///
/// A finished message builds its text once and keeps it, so redrawing the
/// chat does not parse every visible reply again. While [streaming], new text
/// flows in at an even pace and only the last paragraph is laid out again.
class ChatMessageBody extends StatefulWidget {
  const ChatMessageBody({
    super.key,
    required this.text,
    required this.color,
    required this.onCopyCode,
    this.streaming = false,
  });

  final String text;
  final Color color;
  final ValueChanged<String> onCopyCode;
  final bool streaming;

  @override
  State<ChatMessageBody> createState() => _ChatMessageBodyState();
}

class _ChatMessageBodyState extends State<ChatMessageBody>
    with SingleTickerProviderStateMixin {
  /// How long a burst of new text takes to flow in.
  static const _catchUpSeconds = 0.25;
  static const _minCharactersPerSecond = 40.0;

  late final Ticker _ticker = createTicker(_onTick);
  Duration _lastTick = Duration.zero;
  double _shown = 0;
  Widget? _finished;
  final List<({_ChatBlock block, Widget widget})> _blocks = [];

  bool get _animates =>
      widget.streaming && !MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncReveal();
  }

  @override
  void didUpdateWidget(ChatMessageBody oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.text != widget.text ||
        oldWidget.color != widget.color ||
        oldWidget.streaming != widget.streaming) {
      _finished = null;
    }
    if (oldWidget.color != widget.color) _blocks.clear();
    // A replaced reply, such as a safety message, is not a continuation.
    if (!widget.text.startsWith(_visible(oldWidget.text))) {
      _shown = widget.text.length.toDouble();
    }
    _syncReveal();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  void _syncReveal() {
    if (!_animates) {
      _shown = widget.text.length.toDouble();
      _ticker.stop();
      return;
    }
    if (_shown < widget.text.length && !_ticker.isActive) {
      _lastTick = Duration.zero;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final seconds = (elapsed - _lastTick).inMicroseconds / 1e6;
    _lastTick = elapsed;
    final waiting = widget.text.length - _shown;
    final speed = waiting / _catchUpSeconds;
    setState(() {
      _shown +=
          seconds *
          (speed > _minCharactersPerSecond ? speed : _minCharactersPerSecond);
    });
    if (_shown >= widget.text.length) {
      _shown = widget.text.length.toDouble();
      _ticker.stop();
    }
  }

  String _visible(String text) {
    var end = _shown.floor().clamp(0, text.length);
    // Never cut an emoji in half.
    if (end > 0 &&
        end < text.length &&
        (text.codeUnitAt(end) & 0xFC00) == 0xDC00) {
      end++;
    }
    return text.substring(0, end);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.streaming) {
      _blocks.clear();
      return _finished ??= _column([
        for (final block in _splitBlocks(widget.text)) _buildBlock(block),
      ]);
    }
    final blocks = _splitBlocks(_visible(widget.text), paragraphs: true);
    for (var i = 0; i < blocks.length; i++) {
      // Reusing the same widget object lets Flutter skip its layout.
      if (i < _blocks.length && _blocks[i].block == blocks[i]) continue;
      final entry = (
        block: blocks[i],
        widget: _buildBlock(blocks[i], open: i == blocks.length - 1),
      );
      if (i < _blocks.length) {
        _blocks[i] = entry;
      } else {
        _blocks.add(entry);
      }
    }
    _blocks.length = blocks.length;
    return _column([for (final entry in _blocks) entry.widget]);
  }

  Widget _column(List<Widget> children) {
    if (children.length == 1) return children.single;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: children.any((child) => child is _CodeBlock)
          ? CrossAxisAlignment.stretch
          : CrossAxisAlignment.start,
      children: children,
    );
  }

  Widget _buildBlock(_ChatBlock block, {bool open = false}) {
    if (block.language != null) {
      return _CodeBlock(
        language: block.language!,
        code: block.text,
        onCopy: () => widget.onCopyCode(block.text),
      );
    }
    final style = TextStyle(color: widget.color);
    final span = TextSpan(
      style: style,
      children: chatMarkdownSpans(
        open ? _closeOpenBold(block.text) : block.text,
        style: style,
      ),
    );
    // Selection needs a heavier widget, so it waits for the finished reply.
    return widget.streaming ? Text.rich(span) : SelectableText.rich(span);
  }
}

/// Prose has no [language]; code has one, which may be empty.
typedef _ChatBlock = ({String text, String? language, bool closed});

/// A fence without its closing marker runs to the end, so code that is still
/// being written already looks like code.
final _fence = RegExp(r'```([^\n`]*)\n([\s\S]*?)(```|$)');

List<_ChatBlock> _splitBlocks(String text, {bool paragraphs = false}) {
  final blocks = <_ChatBlock>[];
  void addProse(String prose) {
    if (prose.isEmpty) return;
    final parts = paragraphs ? prose.split('\n\n') : [prose];
    for (var i = 0; i < parts.length; i++) {
      final last = i == parts.length - 1;
      if (last && parts[i].isEmpty && parts.length > 1) continue;
      blocks.add((
        // The kept newline draws the blank line between paragraphs.
        text: last ? parts[i] : '${parts[i]}\n',
        language: null,
        closed: !last,
      ));
    }
  }

  var cursor = 0;
  for (final match in _fence.allMatches(text)) {
    addProse(text.substring(cursor, match.start));
    blocks.add((
      text: match.group(2)!,
      language: match.group(1)!.trim(),
      closed: match.group(3)!.isNotEmpty,
    ));
    cursor = match.end;
  }
  addProse(text.substring(cursor));
  return blocks;
}

/// Shows `**Head` as bold straight away instead of flashing the asterisks.
String _closeOpenBold(String text) {
  final trimmed = text.replaceFirst(RegExp(r'\*+$'), '');
  if ('**'.allMatches(trimmed).length.isOdd) return '$trimmed**';
  return '**'.allMatches(text).length.isOdd ? trimmed : text;
}

/// Shown in the reply bubble until the first words arrive.
class ChatThinkingIndicator extends StatelessWidget {
  const ChatThinkingIndicator({super.key});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Semantics(
      liveRegion: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.more_horiz, size: 20, color: color),
          const SizedBox(width: 8),
          Text('Thinking…', style: TextStyle(color: color)),
        ],
      ),
    );
  }
}

class _CodeBlock extends StatelessWidget {
  const _CodeBlock({
    required this.language,
    required this.code,
    required this.onCopy,
  });

  final String language;
  final String code;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Text(
                    language.isEmpty ? 'Code' : language,
                    style: theme.textTheme.labelSmall,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Copy code',
                onPressed: onCopy,
                icon: const Icon(Icons.content_copy, size: 16),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: SelectableText.rich(
              key: const Key('agent_chat_code_block'),
              TextSpan(children: _highlight(code, theme.colorScheme.onSurface)),
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<TextSpan> _highlight(String source, Color foreground) {
    final keyword = RegExp(
      r'\b(?:class|const|final|function|fun|if|else|for|while|return|import|from|async|await|var|let|def|true|false|null)\b',
    );
    final spans = <TextSpan>[];
    var cursor = 0;
    for (final match in keyword.allMatches(source)) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: source.substring(cursor, match.start)));
      }
      spans.add(
        TextSpan(
          text: match.group(0),
          style: TextStyle(color: Colors.lightBlue.shade300),
        ),
      );
      cursor = match.end;
    }
    if (cursor < source.length) {
      spans.add(TextSpan(text: source.substring(cursor)));
    }
    if (spans.isEmpty) {
      spans.add(
        TextSpan(
          text: source,
          style: TextStyle(color: foreground),
        ),
      );
    }
    return spans;
  }
}
