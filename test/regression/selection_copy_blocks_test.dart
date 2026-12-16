import 'package:material_ui/material_ui.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

void _captureClipboard(WidgetTester tester, void Function(String?) onCopy) {
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        onCopy((call.arguments as Map)['text'] as String?);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

Future<void> _pump(WidgetTester tester, GptMarkdown markdown) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(body: SelectionArea(child: markdown)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<String?> _copy(WidgetTester tester) async {
  String? copied;
  _captureClipboard(tester, (text) => copied = text);
  Actions.invoke(
    tester.element(find.byType(GptMarkdown)),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
  return copied;
}

Future<String?> _copyAll(WidgetTester tester, GptMarkdown markdown) async {
  await _pump(tester, markdown);
  tester
      .state<SelectableRegionState>(find.byType(SelectableRegion))
      .selectAll(SelectionChangedCause.keyboard);
  await tester.pump();
  return _copy(tester);
}

void main() {
  const cases = <String, String>{
    'Alpha\n\nBeta': 'Alpha\n\nBeta',
    '1. Alpha\n2. Beta': '1. Alpha\n2. Beta',
    '5. Alpha\n6. Beta': '5. Alpha\n6. Beta',
    '- Alpha\n- Beta': 'Alpha\nBeta',
    '## Title\n\nBody': 'Title\n\nBody',
    '# Title\n\nBody': 'Title\n\nBody',
    'Alpha\nBeta': 'Alpha\nBeta',
    'Intro\n\n1. One\n2. Two\n   - a\n   - b\n3. Three\n\nOutro':
        'Intro\n\n1. One\n2. Two\na\nb\n3. Three\n\nOutro',
    '> quoted\n> more\n\nafter': 'quoted\nmore\n\nafter',
    '```dart\nvoid main() {}\n```\n\ntext': 'void main() {}\n\ntext',
    'x\n\n| a | b |\n|---|---|\n| 1 | 2 |\n\ny': 'x\n\na\tb\n1\t2\n\ny',
    '> [!NOTE]\n> body\n\nafter': 'Note\nbody\n\nafter',
  };
  for (final MapEntry(key: markdown, value: expected) in cases.entries) {
    testWidgets('select all, copy: ${markdown.replaceAll('\n', r'\n')}', (
      tester,
    ) async {
      expect(await _copyAll(tester, GptMarkdown(markdown)), expected);
    });
  }

  testWidgets('part of an ordered item copies without its number', (
    tester,
  ) async {
    await _pump(tester, const GptMarkdown('1. Alpha\n2. Beta gamma'));
    final paragraph = tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .firstWhere((p) => p.text.toPlainText().contains('Beta gamma'));
    final text = paragraph.text.toPlainText();
    Offset at(int offset) => paragraph.localToGlobal(
      paragraph.getOffsetForCaret(TextPosition(offset: offset), Rect.zero) +
          Offset(0, paragraph.size.height / 2),
    );
    final gamma = text.indexOf('gamma');
    final gesture = await tester.startGesture(
      at(gamma),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(at(gamma + 'gamma'.length));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(await _copy(tester), 'gamma');
  });

  testWidgets('a drag across two items keeps the second number', (
    tester,
  ) async {
    await _pump(tester, const GptMarkdown('1. Alpha\n2. Beta'));
    RenderParagraph item(String word) => tester
        .renderObjectList<RenderParagraph>(find.byType(RichText))
        .firstWhere((p) => p.text.toPlainText() == word);
    Offset at(RenderParagraph p, int offset) => p.localToGlobal(
      p.getOffsetForCaret(TextPosition(offset: offset), Rect.zero) +
          Offset(0, p.size.height / 2),
    );
    final gesture = await tester.startGesture(
      at(item('Alpha'), 2),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(at(item('Beta'), 4));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(await _copy(tester), 'pha\n2. Beta');
  });

  testWidgets('an orderedListBuilder supplies its own number', (tester) async {
    final copied = await _copyAll(
      tester,
      GptMarkdown(
        '1. Alpha\n2. Beta',
        orderedListBuilder: (context, no, child, config) => Row(
          children: [
            Text('($no)'),
            Flexible(child: child),
          ],
        ),
      ),
    );
    expect(copied, '(1)Alpha\n(2)Beta');
  });

  testWidgets('right-to-left text keeps its blocks and numbers', (
    tester,
  ) async {
    final copied = await _copyAll(
      tester,
      const GptMarkdown(
        'مرحبا\n\n1. واحد\n2. اثنان',
        textDirection: TextDirection.rtl,
      ),
    );
    expect(copied, 'مرحبا\n\n1. واحد\n2. اثنان');
  });
}
