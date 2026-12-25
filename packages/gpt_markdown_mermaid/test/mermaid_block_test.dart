import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/custom_widgets/code_field.dart';
import 'package:gpt_markdown/custom_widgets/selectable_adapter.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:gpt_markdown_mermaid/gpt_markdown_mermaid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mermaid_flutter/mermaid_flutter.dart';

const _flow = 'flowchart TD\n  A[Start] --> B{Works?}\n  B -->|yes| C[Ship]';
String _fence(String body) => '```mermaid\n$body\n```';

final _painted = find.byWidgetPredicate(
  (w) => w is CustomPaint && w.painter is ScenePainter,
);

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
    expect(tester.getSize(_painted).width, greaterThan(300));
    expect(tester.getRect(_painted).right, lessThanOrEqualTo(300.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a small diagram keeps its size', (tester) async {
    await _pump(tester, _fence('flowchart TD\n  A --> B'), width: 700);
    expect(
      tester.getRect(_painted).width,
      moreOrLessEquals(tester.getSize(_painted).width, epsilon: 0.01),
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
    MermaidTheme? theme() =>
        tester.widget<MermaidDiagram>(find.byType(MermaidDiagram)).theme;
    await _pump(tester, _fence(_flow));
    expect(theme(), isNull);
    await _pump(tester, _fence(_flow), dark: true);
    await tester.pumpAndSettle();
    expect(theme(), MermaidTheme.darkTheme);
  });

  testWidgets('a screen reader reaches the nodes', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _fence(_flow));
    expect(find.bySemanticsLabel('Mermaid diagram'), findsOneWidget);
    expect(find.bySemanticsLabel('Start'), findsOneWidget);
    handle.dispose();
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
      'gantt\n  title Plan\n  section A\n  Task :a1, 2026-01-01, 5d',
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
