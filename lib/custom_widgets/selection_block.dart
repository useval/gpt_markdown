import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A block of Markdown content whose selected text is copied as a separate
/// block.
///
/// Flutter joins the selected text of sibling widgets without any separator,
/// so paragraphs, headings, and list items laid out apart on screen would
/// otherwise be copied as a single run of text. Each [SelectionBlock] reports
/// its [separator], which is inserted only between two pieces of selected
/// text.
///
/// If there is no enclosing `SelectionArea`, this widget builds [child]
/// unchanged.
class SelectionBlock extends StatefulWidget {
  /// Creates a selectable block with the given [separator].
  const SelectionBlock({
    super.key,
    required this.separator,
    this.prefix,
    required this.child,
  });

  /// The text inserted between this block and any selected text before it.
  ///
  /// A separator made only of line breaks is treated as a minimum: if the
  /// preceding text already ends with line breaks, only the missing ones are
  /// added.
  final String separator;

  /// Text copied before this block's content, such as the number of an
  /// ordered list item.
  ///
  /// The prefix is included only when the selection starts at the beginning
  /// of this block.
  final String? prefix;

  /// The widget below this widget in the tree.
  final Widget child;

  @override
  State<SelectionBlock> createState() => _SelectionBlockState();
}

class _SelectionBlockState extends State<SelectionBlock> {
  final _SelectionBlockDelegate _delegate = _SelectionBlockDelegate();

  @override
  void initState() {
    super.initState();
    _delegate
      ..separator = widget.separator
      ..prefix = widget.prefix;
  }

  @override
  void didUpdateWidget(SelectionBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    _delegate
      ..separator = widget.separator
      ..prefix = widget.prefix;
  }

  @override
  void dispose() {
    _delegate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (SelectionContainer.maybeOf(context) == null) {
      return widget.child;
    }
    return SelectionContainer(delegate: _delegate, child: widget.child);
  }
}

class _BlockContent extends SelectedContent {
  const _BlockContent({required super.plainText, required this.separator});

  final String separator;
}

class _SelectionBlockDelegate extends StaticSelectionContainerDelegate {
  String separator = '';
  String? prefix;

  /// Schedules a frame if none is in progress.
  ///
  /// A nested [SelectionContainer] registers with its parent in a post-frame
  /// callback. When that happens outside a frame, the parent would otherwise
  /// wait for the next unrelated frame before it can select this content.
  static void _ensureFrame() {
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.idle) {
      scheduler.scheduleFrame();
    }
  }

  @override
  void add(Selectable selectable) {
    super.add(selectable);
    _ensureFrame();
  }

  @override
  void remove(Selectable selectable) {
    super.remove(selectable);
    _ensureFrame();
  }

  @override
  void didChangeSelectables() {
    super.didChangeSelectables();
    _ensureFrame();
  }

  @override
  SelectedContent? getSelectedContent() {
    final buffer = StringBuffer();
    var trailingNewlines = 0;
    String? owed;
    for (final selectable in selectables) {
      final content = selectable.getSelectedContent();
      if (content == null || content.plainText.isEmpty) {
        continue;
      }
      final own = content is _BlockContent ? content.separator : null;
      final separator = own ?? owed;
      if (buffer.isNotEmpty && separator != null) {
        if (_isLineBreaks(separator)) {
          if (trailingNewlines < separator.length) {
            buffer.write(separator.substring(trailingNewlines));
          }
        } else {
          buffer.write(separator);
        }
      }
      buffer.write(content.plainText);
      trailingNewlines = _trailingNewlines(content.plainText);
      owed = own;
    }
    if (buffer.isEmpty) {
      return null;
    }
    final body = buffer.toString().trimRight();
    if (body.isEmpty) {
      return null;
    }
    final prefix = this.prefix;
    final text = prefix != null && _selectionIncludesStart()
        ? '$prefix$body'
        : body;
    return _BlockContent(plainText: text, separator: separator);
  }

  bool _selectionIncludesStart() {
    final range = getSelection();
    return range != null && math.min(range.startOffset, range.endOffset) == 0;
  }

  static bool _isLineBreaks(String text) {
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) != 0x0A) {
        return false;
      }
    }
    return true;
  }

  static int _trailingNewlines(String text) {
    var count = 0;
    while (count < text.length &&
        text.codeUnitAt(text.length - 1 - count) == 0x0A) {
      count++;
    }
    return count;
  }
}
