import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/custom_widgets/selectable_adapter.dart';
import 'package:gpt_markdown/gpt_markdown.dart';

Future<String?> _copy(WidgetTester tester, {bool selectAll = true}) async {
  String? copied;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'Clipboard.setData') {
        copied = (call.arguments as Map)['text'] as String?;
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
  if (selectAll) {
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion))
        .selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
  }
  Actions.invoke(
    tester.element(find.byType(SelectableAdapter)),
    CopySelectionTextIntent.copy,
  );
  await tester.pump();
  return copied;
}

Widget _adapter(String text) => MaterialApp(
  home: Scaffold(
    body: SelectionArea(
      child: SelectableAdapter(
        selectedText: text,
        child: SelectionContainer.disabled(child: Text(text)),
      ),
    ),
  ),
);

void main() {
  testWidgets('copies the latest text after an update', (tester) async {
    await tester.pumpWidget(_adapter('first'));
    await tester.pumpWidget(_adapter('second'));
    await tester.pumpAndSettle();
    expect(await _copy(tester), 'second');
  });

  testWidgets('copies the latest text when it changes while selected', (
    tester,
  ) async {
    await tester.pumpWidget(_adapter('first'));
    await tester.pumpAndSettle();
    tester
        .state<SelectableRegionState>(find.byType(SelectableRegion))
        .selectAll(SelectionChangedCause.keyboard);
    await tester.pump();
    await tester.pumpWidget(_adapter('second'));
    expect(await _copy(tester, selectAll: false), 'second');
  });

  testWidgets('a block LaTeX builder copies the updated formula', (
    tester,
  ) async {
    for (final source in [r'$$x=1$$', r'$$x=2$$']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: GptMarkdown(
                source,
                useDollarSignsForLatex: true,
                blockLatexBuilder: (math) => SelectableAdapter(
                  selectedText: math.tex,
                  child: SelectionContainer.disabled(child: Text(math.tex)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('x=2'), findsOneWidget);
    expect(await _copy(tester), 'x=2');
  });

  testWidgets('an inline LaTeX builder copies the updated formula', (
    tester,
  ) async {
    for (final source in [r'Value \(x=1\)', r'Value \(x=2\)']) {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SelectionArea(
              child: GptMarkdown(
                source,
                inlineLatexBuilder: (math) => math.asWidgetSpan(
                  SelectableAdapter(
                    selectedText: math.tex,
                    child: SelectionContainer.disabled(child: Text(math.tex)),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }
    expect(await _copy(tester), contains('x=2'));
  });

  testWidgets('builds its child without a SelectionArea', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: SelectableAdapter(selectedText: 'a', child: Text('a')),
      ),
    );
    await tester.pumpWidget(
      const MaterialApp(
        home: SelectableAdapter(selectedText: 'b', child: Text('b')),
      ),
    );
    expect(find.text('b'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
