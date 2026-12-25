/// Mermaid diagrams for gpt_markdown.
///
/// ```dart
/// GptMarkdown(reply, blockComponents: const [mermaidBlock]);
/// ```
library;

import 'package:flutter/widgets.dart';
import 'package:gpt_markdown/custom_widgets/selectable_adapter.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';

/// Draws ` ```mermaid ` fences as diagrams.
///
/// A diagram wider than the reply shrinks to fit. One that is still
/// streaming, or that cannot be read, is shown as a code block.
const MarkdownBlockComponent mermaidBlock = MarkdownBlockComponent(
  syntax: FencedBlockSyntax(
    type: 'mermaid',
    opening: '```mermaid',
    closing: '```',
  ),
  builder: _buildDiagram,
);

/// Layout runs on the UI thread, so a source long enough to stall it is left
/// as code. Mermaid.js refuses more than 50,000 characters for the same
/// reason; a phone needs a lower limit.
const _maxSource = 10000;

Widget _buildDiagram(
  BuildContext context,
  MdCustomBlock node,
  GptMarkdownConfig config,
) {
  Widget code() => codeBlockWidget(
    context,
    config,
    name: node.type,
    code: node.body,
    closed: node.closed,
  );
  if (!node.closed ||
      node.body.trim().isEmpty ||
      node.body.length > _maxSource) {
    return code();
  }
  // The text colour says whether the reply is on a dark surface.
  final ink = config.style?.color ?? DefaultTextStyle.of(context).style.color;
  final dark = ink != null && ink.computeLuminance() > 0.5;
  return SelectableAdapter(
    selectedText: '```mermaid\n${node.body}\n```',
    child: Semantics(
      container: true,
      explicitChildNodes: true,
      label: 'Mermaid diagram',
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: LayoutBuilder(
          builder: (context, constraints) => FittedBox(
            fit: BoxFit.scaleDown,
            child: ClipRRect(
              borderRadius: const BorderRadius.all(Radius.circular(8)),
              child: MermaidDiagram(
                source: node.body,
                theme: dark ? MermaidTheme.darkTheme : null,
                semanticNodes: true,
                keepLastGoodSceneOnError: false,
                // FittedBox leaves its child unbounded; a code block needs the
                // reply's width back.
                errorBuilder: (context, error) => SizedBox(
                  width: constraints.hasBoundedWidth
                      ? constraints.maxWidth
                      : 560,
                  child: code(),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
