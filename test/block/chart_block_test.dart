import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/custom_widgets/code_field.dart';
import 'package:gpt_markdown/custom_widgets/selectable_adapter.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart';

const _bar = {
  'type': 'bar',
  'title': 'Sales',
  'labels': ['Q1', 'Q2', 'Q3'],
  'series': [
    {
      'name': '2025',
      'values': [12, 18, 9],
    },
    {
      'name': '2026',
      'values': [15, 21.5, 14],
    },
  ],
};

String _fence(Object? json) => '```chart\n${jsonEncode(json)}\n```';

Finder get _canvas => find.byWidgetPredicate(
  (w) =>
      w is CustomPaint && w.painter.runtimeType.toString() == '_ChartPainter',
);

Future<void> _pump(
  WidgetTester tester,
  String markdown, {
  double width = 360,
  double textScale = 1,
  bool register = true,
  bool streaming = false,
  TextDirection direction = TextDirection.ltr,
  CodeBlockBuilder? codeBuilder,
}) => tester.pumpWidget(
  MaterialApp(
    home: Scaffold(
      body: MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: SingleChildScrollView(
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: GptMarkdown(
                markdown,
                isStreaming: streaming,
                textDirection: direction,
                codeBuilder: codeBuilder,
                blockComponents: register ? const [chartBlock] : null,
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('draws a bar chart with its title and legend', (tester) async {
    await _pump(tester, 'Before\n\n${_fence(_bar)}\n\nAfter');
    expect(_canvas, findsOneWidget);
    expect(find.byType(CodeField), findsNothing);
    expect(find.text('Sales'), findsOneWidget);
    expect(find.textContaining('2025', findRichText: true), findsOneWidget);
    expect(find.textContaining('After', findRichText: true), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('draws every type at every size without errors', (tester) async {
    final charts = [
      for (final type in ['bar', 'line', 'pie'])
        for (final values in [
          [0.001, 0.002, 0.0015],
          [1200000, 3400000, 2],
          [5, 5, 5],
          [0, 0, 7],
          [999999999999999, 1, 0],
          if (type != 'pie') ...[
            [-4, 3, -1],
            [-4, -3, -1],
            [0, 0, 0],
          ],
        ])
          {
            'type': type,
            'labels': ['A long category name', 'B', 3],
            'values': values,
          },
      {
        'type': 'line',
        'labels': [for (var i = 0; i < 200; i++) 'day $i'],
        'values': [for (var i = 0; i < 200; i++) i % 17],
      },
      {
        'type': 'bar',
        'labels': ['only'],
        'values': [3],
      },
    ];
    for (final width in [40.0, 320.0, 900.0]) {
      for (final scale in [1.0, 3.0]) {
        for (final chart in charts) {
          await _pump(
            tester,
            _fence(chart),
            width: width,
            textScale: scale,
            direction: TextDirection.rtl,
          );
          expect(_canvas, findsOneWidget, reason: '$chart');
          expect(tester.takeException(), isNull, reason: '$chart at $width');
        }
      }
    }
  });

  testWidgets('shrinks to a narrow screen and stops growing on a wide one', (
    tester,
  ) async {
    await _pump(tester, _fence(_bar), width: 280);
    expect(tester.getSize(_canvas).width, 280);
    await _pump(tester, _fence(_bar), width: 780);
    expect(tester.getSize(_canvas).width, 560);
  });

  testWidgets('shows code until the closing fence arrives', (tester) async {
    final whole = _fence(_bar);
    for (var end = 9; end < whole.length; end += 7) {
      await _pump(tester, whole.substring(0, end), streaming: true);
      expect(_canvas, findsNothing);
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(CodeField), findsOneWidget);
    await _pump(tester, whole, streaming: true);
    expect(_canvas, findsOneWidget);
    expect(find.byType(CodeField), findsNothing);
  });

  testWidgets('a chart that cannot be read stays a code block', (tester) async {
    Map<String, Object?> without(String key) => {..._bar}..remove(key);
    final broken = <String>[
      '```chart\n{"type": "bar", "labels": [\n```',
      '```chart\n```',
      _fence([1, 2]),
      _fence(without('type')),
      _fence(without('labels')),
      _fence(without('series')),
      _fence({..._bar, 'type': 'radar'}),
      _fence({..._bar, 'title': 4}),
      _fence({..._bar, 'labels': <String>[]}),
      _fence({..._bar, 'series': <Object>[]}),
      _fence({
        'type': 'bar',
        'labels': ['a', 'b'],
        'values': [1],
      }),
      _fence({
        'type': 'bar',
        'labels': ['a', 'b'],
        'values': [1, 'two'],
      }),
      _fence({
        'type': 'pie',
        'labels': ['a', 'b'],
        'values': [1, -1],
      }),
      _fence({
        'type': 'pie',
        'labels': ['a', 'b'],
        'values': [0, 0],
      }),
      '```chart\n{"type":"bar","labels":["a"],"values":[1e999]}\n```',
      _fence({
        'type': 'line',
        'labels': [for (var i = 0; i < 201; i++) i],
        'values': [for (var i = 0; i < 201; i++) i],
      }),
    ];
    for (final source in broken) {
      await _pump(tester, source);
      expect(_canvas, findsNothing, reason: source);
      expect(find.byType(CodeField), findsOneWidget, reason: source);
      expect(tester.takeException(), isNull, reason: source);
    }
  });

  testWidgets('the fallback goes through codeBuilder', (tester) async {
    await _pump(
      tester,
      '```chart\nnot json\n```',
      codeBuilder: (context, name, code, closed) => Text('$name|$code|$closed'),
    );
    expect(find.text('chart|not json|true'), findsOneWidget);
  });

  testWidgets('a pie with more slices than colours becomes bars', (
    tester,
  ) async {
    await _pump(
      tester,
      _fence({
        'type': 'pie',
        'labels': [for (var i = 0; i < 9; i++) 'slice $i'],
        'values': [for (var i = 0; i < 9; i++) i + 1],
      }),
    );
    expect(_canvas, findsOneWidget);
    expect(find.textContaining('%', findRichText: true), findsNothing);
  });

  testWidgets('a pie legend carries each value and its share', (tester) async {
    await _pump(
      tester,
      _fence({
        'type': 'pie',
        'labels': ['Rent', 'Food'],
        'values': [900, 300],
      }),
    );
    expect(
      find.textContaining('Rent  900 (75%)', findRichText: true),
      findsOneWidget,
    );
  });

  testWidgets('a screen reader hears the values', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, _fence(_bar));
    expect(
      find.bySemanticsLabel(
        'bar chart, Sales. 2025: Q1 12, Q2 18, Q3 9. '
        '2026: Q1 15, Q2 21.5, Q3 14',
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('copying a chart copies its Markdown', (tester) async {
    await _pump(tester, _fence(_bar));
    final adapter = tester.widget<SelectableAdapter>(
      find.byType(SelectableAdapter),
    );
    expect(adapter.selectedText, _fence(_bar));
  });

  testWidgets('works inside a list item and a quote', (tester) async {
    final body = jsonEncode(_bar);
    await _pump(tester, '- Item\n\n  ```chart\n  $body\n  ```');
    expect(_canvas, findsOneWidget);
    await _pump(tester, '> ```chart\n> $body\n> ```');
    expect(_canvas, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('without chartBlock the fence is an ordinary code block', (
    tester,
  ) async {
    await _pump(tester, _fence(_bar), register: false);
    expect(_canvas, findsNothing);
    expect(tester.widget<CodeField>(find.byType(CodeField)).name, 'chart');
  });

  testWidgets('a bar is as long as its value', (tester) async {
    await _pump(
      tester,
      _fence({
        'type': 'bar',
        'labels': ['a', 'b'],
        'values': [100, 50],
      }),
    );
    final heights = <double>[];
    expect(
      tester.renderObject(_canvas),
      paints..something((method, arguments) {
        if (method == #drawRRect) {
          heights.add((arguments.first as RRect).height);
        }
        return heights.length == 2;
      }),
    );
    expect(heights.first, moreOrLessEquals(heights.last * 2, epsilon: 0.01));
  });
}
