import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/custom_widgets/code_field.dart';
import 'package:gpt_markdown/custom_widgets/selectable_adapter.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:gpt_markdown_mermaid/gpt_markdown_mermaid.dart';
import 'package:gpt_markdown_mermaid/src/diagram_view.dart';
import 'package:gpt_markdown_mermaid/src/drawable_source.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mermaid_core/mermaid_core.dart' as core;

const _flow = 'flowchart TD\n  A[Start] --> B{Works?}\n  B -->|yes| C[Ship]';
String _fence(String body) => '```mermaid\n$body\n```';

final _painted = find.byType(DiagramView);
RenderDiagram _render(WidgetTester tester) => tester.renderObject(_painted);

Future<void> _pump(
  WidgetTester tester,
  String markdown, {
  double width = 360,
  bool dark = false,
  bool register = true,
  CodeBlockBuilder? codeBuilder,
}) => tester.pumpWidget(
  MaterialApp(
    theme: ThemeData(brightness: dark ? Brightness.dark : Brightness.light),
    home: Scaffold(
      body: SingleChildScrollView(
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: GptMarkdown(
              markdown,
              codeBuilder: codeBuilder,
              blockComponents: register ? const [mermaidBlock] : null,
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('draws a diagram between the text around it', (tester) async {
    await _pump(tester, 'Before\n\n${_fence(_flow)}\n\nAfter');
    expect(_painted, findsOneWidget);
    expect(find.byType(CodeField), findsNothing);
    expect(find.textContaining('After', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a wide diagram shrinks to fit', (tester) async {
    final wide = [
      'flowchart LR',
      for (var i = 0; i < 12; i++) '  n$i[Step number $i] --> n${i + 1}[Next]',
    ].join('\n');
    await _pump(tester, _fence(wide), width: 300);
    final natural = _render(tester).getMaxIntrinsicWidth(double.infinity);
    expect(natural, greaterThan(300));
    expect(tester.getSize(_painted).width, 300);

    expect(tester.takeException(), isNull);
  });

  testWidgets('a small diagram keeps its size', (tester) async {
    await _pump(tester, _fence('flowchart TD\n  A --> B'), width: 700);
    expect(
      tester.getSize(_painted).width,
      _render(tester).getMaxIntrinsicWidth(double.infinity),
    );
  });

  testWidgets('shows code until the closing fence arrives', (tester) async {
    final whole = _fence(_flow);
    for (var end = 11; end < whole.length; end += 5) {
      await _pump(tester, whole.substring(0, end));
      expect(_painted, findsNothing);
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(CodeField), findsOneWidget);
    await _pump(tester, whole);
    expect(_painted, findsOneWidget);
  });

  testWidgets('a source that cannot be drawn stays a code block', (
    tester,
  ) async {
    for (final body in [
      'not a diagram',
      'flowchart TD\n  A[[[ --> ',
      '',
      '$_flow\n%% ${'x' * 10000}',
    ]) {
      await _pump(tester, _fence(body));
      expect(_painted, findsNothing, reason: body);
      expect(find.byType(CodeField), findsOneWidget, reason: body);
      expect(tester.getSize(find.byType(CodeField)).width, 360);
      expect(tester.takeException(), isNull, reason: body);
    }
  });

  testWidgets('the fallback goes through codeBuilder', (tester) async {
    await _pump(
      tester,
      _fence('nope'),
      codeBuilder: (context, name, code, closed) => Text('$name|$code|$closed'),
    );
    expect(find.text('mermaid|nope|true'), findsOneWidget);
  });

  testWidgets('follows a dark theme', (tester) async {
    await _pump(tester, _fence(_flow));
    final light = _render(tester).scene;
    await _pump(tester, _fence(_flow), dark: true);
    await tester.pumpAndSettle();
    expect(_render(tester).scene, isNot(same(light)));
    // Neither paints a panel of its own over the reply.
    expect(light.background, isNull);
    expect(_render(tester).scene.background, isNull);
  });

  testWidgets('a rebuild does not lay the diagram out again', (tester) async {
    await _pump(tester, _fence(_flow));
    final first = _render(tester).scene;
    await _pump(tester, '${_fence(_flow)}\n\nMore text');
    expect(_render(tester).scene, same(first));
  });

  testWidgets('a screen reader hears the text in the diagram', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _fence(_flow));
    expect(
      find.bySemanticsLabel(
        RegExp(r'^Mermaid diagram: (?=.*Start)(?=.*Works\?)(?=.*yes)'),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('works in the wrappers chat bubbles use', (tester) async {
    for (final bubble in <Widget Function(Widget)>[
      (child) => IntrinsicWidth(child: child),
      (child) => IntrinsicHeight(child: child),
      (child) => IntrinsicWidth(child: IntrinsicHeight(child: child)),
    ]) {
      for (final width in [200.0, 700.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: width),
                  child: bubble(
                    GptMarkdown(
                      _fence('flowchart LR\n A[One] --> B[Two] --> C[Three]'),
                      blockComponents: const [mermaidBlock],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
        expect(tester.getSize(_painted).width, lessThanOrEqualTo(width));
        final size = tester.getSize(_painted);
        final render = _render(tester);
        final natural = render.getMaxIntrinsicWidth(double.infinity);
        if (natural > width) {
          expect(
            size.height,
            moreOrLessEquals(render.getMinIntrinsicHeight(size.width)),
          );
        }
      }
    }
  });

  group('a diagram that would stall the app stays code', () {
    String sides(int n) =>
        'flowchart TD\n${[for (var i = 0; i < n; i++) 'a$i'].join(' & ')}'
        ' --> ${[for (var i = 0; i < n; i++) 'b$i'].join(' & ')}';

    final refused = {
      'a packet with a billion bits': 'packet-beta\n0-999999999: "x"',
      'a gantt chart over ten thousand years':
          'gantt\n dateFormat YYYY-MM-DD\n excludes weekends\n'
          ' T :a, 2026-01-01, 9999999d',
      'nine hundred links in one line': sides(30),
      'the same behind front matter': '---\ntitle: x\n---\n${sides(30)}',
      'the same behind a directive': '%%{init: {"a": 1}}%%\n${sides(30)}',
      'the same on one line of statements':
          'flowchart TD; ${List.filled(120, 'a-->b').join('; ')}',
      'a packet behind front matter':
          '---\nconfig: {}\n---\npacket-beta\n0-999999999: "x"',
      'a mind map of two hundred ideas':
          'mindmap\n root\n${[for (var i = 0; i < 200; i++) '  n$i'].join('\n')}',
      'too many lines':
          'sequenceDiagram\n${List.filled(101, 'A->>B: hi').join('\n')}',
    };
    for (final MapEntry(key: name, value: source) in refused.entries) {
      testWidgets(name, (tester) async {
        expect(drawableSource(source), isNull);
        final watch = Stopwatch()..start();
        await _pump(tester, _fence(source));
        expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
        expect(_painted, findsNothing);
        expect(find.byType(CodeField), findsOneWidget);
      });
    }

    const line = 'flowchart TD\n A --> B\n';
    final endless = {
      'a tiny dash on a link': '$line linkStyle 0 stroke-dasharray:0.0000001',
      'a small dash on a link': '$line linkStyle 0 stroke-dasharray:0.00001',
      'a tiny dash on a node':
          '$line classDef x stroke-dasharray:0.00001\n class A x',
      'a tiny dash among zeros':
          '$line linkStyle 0 stroke-dasharray:0 0.0000001',
    };
    for (final MapEntry(key: name, value: source) in endless.entries) {
      testWidgets(name, (tester) async {
        // The text is fine; only the finished drawing shows the work.
        expect(drawableSource(source), isNotNull);
        await _pump(tester, _fence(source));
        expect(_painted, findsNothing);
        expect(find.byType(CodeField), findsOneWidget);
      });
    }

    testWidgets('and so are the largest diagrams with dashed links', (
      tester,
    ) async {
      String links(String head, int count, String Function(int) link) =>
          '$head\n${[for (var i = 0; i < count; i++) link(i)].join('\n')}';
      for (final source in [
        links('classDiagram', 40, (i) => 'A${i % 12} ..> B${i % 17}'),
        links('flowchart TD', 98, (i) => 'A${i % 25} -.-> B${i % 31}'),
        links(
          'sequenceDiagram',
          95,
          (i) => 'P${i % 12}-->>P${(i * 5 + 1) % 12}: ok',
        ),
      ]) {
        await _pump(tester, _fence(source));
        expect(_painted, findsOneWidget, reason: source);
      }
    });

    test('ordinary dashes on an enormous line', () {
      core.RenderScene scene(double width) => core.RenderScene(
        size: core.Size(width, 10),
        nodes: [
          core.SceneShape(
            geometry: core.RectGeometry(core.Rect.fromLTWH(0, 0, width, 10)),
            stroke: const core.SceneStroke(
              color: core.Color(0xff000000),
              width: 1,
              dash: [5, 5],
            ),
          ),
        ],
      );
      expect(isPaintable(scene(500)), isTrue);
      expect(isPaintable(scene(1e9)), isFalse);
      expect(isPaintable(scene(double.infinity)), isFalse);
      expect(isPaintable(scene(double.nan)), isFalse);
    });

    testWidgets('but ordinary dashes are drawn', (tester) async {
      await _pump(
        tester,
        _fence(
          'flowchart TD\n A -.-> B\n B --> C\n'
          ' linkStyle 1 stroke-dasharray:5 5\n style A stroke-dasharray:0',
        ),
      );
      expect(_painted, findsOneWidget);
    });

    test('a directive hidden inside another does not get through', () {
      const init = '{init: {"flowchart": {"nodeSpacing": 1}}}%%';
      expect(drawableSource('%%%%{x}%%$init\n$_flow'), _flow);
      var nested = '%%$init';
      for (var i = 0; i < 6; i++) {
        nested = '%${nested.substring(0, 1)}%%{x}%%${nested.substring(2)}';
      }
      expect(drawableSource('$nested\n$_flow') ?? '', isNot(contains('%%{')));
    });

    testWidgets('and the largest that is drawn is quick', (tester) async {
      final watch = Stopwatch()..start();
      await _pump(tester, _fence(sides(10)));
      expect(_painted, findsOneWidget);
      expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
    });
  });

  test('settings in the source are dropped, the diagram kept', () {
    expect(
      drawableSource(
        '---\nconfig:\n  theme: forest\n---\n%%{init: {\n"theme":"dark"}}%%\n'
        '%% a note\n\n$_flow',
      ),
      _flow,
    );
  });

  testWidgets('copying a diagram copies its Markdown', (tester) async {
    await _pump(tester, _fence(_flow));
    expect(
      tester
          .widget<SelectableAdapter>(find.byType(SelectableAdapter))
          .selectedText,
      _fence(_flow),
    );
  });

  testWidgets('draws the diagrams models write most', (tester) async {
    for (final body in [
      'sequenceDiagram\n  Alice->>Bob: Hi\n  Bob-->>Alice: Hello',
      'classDiagram\n  Animal <|-- Duck\n  Animal : +int age',
      'stateDiagram-v2\n  [*] --> Idle\n  Idle --> [*]',
      'erDiagram\n  USER ||--o{ ORDER : places',
      'pie title Pets\n  "Dogs" : 3\n  "Cats" : 2',
      'mindmap\n  root((Idea))\n    One\n    Two',
      'timeline\n  title History\n  2024 : First\n  2025 : Second',
      'gitGraph\n  commit\n  branch dev\n  commit',
    ]) {
      await _pump(tester, _fence(body));
      expect(_painted, findsOneWidget, reason: body);
      expect(tester.takeException(), isNull, reason: body);
    }
  });

  testWidgets('without mermaidBlock the fence is an ordinary code block', (
    tester,
  ) async {
    await _pump(tester, _fence(_flow), register: false);
    expect(_painted, findsNothing);
    expect(tester.widget<CodeField>(find.byType(CodeField)).name, 'mermaid');
  });
}
