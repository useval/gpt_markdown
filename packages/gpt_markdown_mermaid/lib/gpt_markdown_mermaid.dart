/// Mermaid diagrams for gpt_markdown.
///
/// ```dart
/// GptMarkdown(reply, blockComponents: const [mermaidBlock]);
/// ```
library;

import 'package:flutter/widgets.dart';
// `SelectableAdapter` is public API of gpt_markdown at this path; the main
// library does not re-export it.
import 'package:gpt_markdown/custom_widgets/selectable_adapter.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;
import 'package:mermaid_flutter/mermaid_flutter.dart';

import 'src/diagram_view.dart';
import 'src/drawable_source.dart';

/// Draws ` ```mermaid ` fences as diagrams.
///
/// A diagram wider than the reply shrinks to fit. A fence is shown as a code
/// block while it is still streaming, when it cannot be read, when it holds a
/// diagram type this package does not draw, and when it is large enough to
/// make the app stutter.
const MarkdownBlockComponent mermaidBlock = MarkdownBlockComponent(
  syntax: FencedBlockSyntax(
    type: 'mermaid',
    opening: '```mermaid',
    closing: '```',
  ),
  builder: _buildDiagram,
);

Widget _buildDiagram(
  BuildContext context,
  MdCustomBlock node,
  GptMarkdownConfig config,
) => _MermaidBlock(node: node, config: config);

class _MermaidBlock extends StatefulWidget {
  const _MermaidBlock({required this.node, required this.config});

  final MdCustomBlock node;
  final GptMarkdownConfig config;

  @override
  State<_MermaidBlock> createState() => _MermaidBlockState();
}

class _MermaidBlockState extends State<_MermaidBlock> {
  core.RenderScene? _scene;

  /// What [_scene] was laid out from, so a rebuild does not repeat the work.
  (String, bool)? _laidOut;

  /// The diagram, or null when the fence is to be shown as code.
  core.RenderScene? _sceneFor(String body, {required bool dark}) {
    if (_laidOut == (body, dark)) return _scene;
    _laidOut = (body, dark);
    _scene = null;
    final source = drawableSource(body);
    if (source == null) return null;
    try {
      final scene = core.Mermaid(
        measurer: const FlutterTextMeasurer(),
        theme: dark ? core.MermaidTheme.darkTheme : null,
      ).render(source);
      if (scene.size.width > 0 && scene.size.height > 0 && isPaintable(scene)) {
        // Without a background the diagram sits on the reply's own surface.
        _scene = core.RenderScene(size: scene.size, nodes: scene.nodes);
      }
    } catch (_) {
      // Whatever went wrong, the reader still gets the source.
    }
    return _scene;
  }

  @override
  Widget build(BuildContext context) {
    final node = widget.node;
    final config = widget.config;
    // The text colour says whether the reply is on a dark surface.
    final ink = config.style?.color ?? DefaultTextStyle.of(context).style.color;
    final scene = node.closed
        ? _sceneFor(
            node.body,
            dark: ink != null && ink.computeLuminance() > 0.5,
          )
        : null;
    if (scene == null) {
      return codeBlockWidget(
        context,
        config,
        name: node.type,
        code: node.body,
        closed: node.closed,
      );
    }
    return SelectableAdapter(
      selectedText: '```mermaid\n${node.body}\n```',
      child: Semantics(
        container: true,
        image: true,
        label: 'Mermaid diagram: ${sceneText(scene).join(', ')}',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: DiagramView(scene: scene),
        ),
      ),
    );
  }
}
