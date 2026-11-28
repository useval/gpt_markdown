import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/gpt_markdown.dart';
import 'package:material_ui/material_ui.dart'
    show Material, MaterialApp, Scaffold;

/// Apps built on Cupertino, a plain `WidgetsApp` or an overlay have no
/// `Material` above `GptMarkdown`. Everything the document builds must still
/// work there, and an app that has one must keep using its own.

const _everything =
    '- [ ] todo\n'
    '- [x] done\n'
    '\n'
    '( ) no\n'
    '(x) yes\n'
    '\n'
    '```dart\n'
    'void main() {}\n'
    '```\n'
    '\n'
    '| a | b |\n'
    '|---|---|\n'
    '| 1 | 2 |\n'
    '\n'
    'A [link](https://useval.ai) and `code`.\n';

/// An app with an overlay and a navigator but no `Material`, as a Cupertino
/// or plain `WidgetsApp` app has.
Widget _app(Widget home) => WidgetsApp(
  color: const Color(0xFF000000),
  home: home,
  pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
    settings: settings,
    pageBuilder: (context, _, _) => builder(context),
  ),
);

/// The widget [GptMarkdown] builds directly.
Widget _builtBy(WidgetTester tester) {
  late Widget child;
  tester
      .element(find.byType(GptMarkdown))
      .visitChildren((e) => child = e.widget);
  return child;
}

void main() {
  testWidgets('GptMarkdown renders in an app with no Material', (tester) async {
    await tester.pumpWidget(
      _app(const SingleChildScrollView(child: GptMarkdown(_everything))),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('todo', findRichText: true), findsOneWidget);
    expect(_builtBy(tester), isA<Material>());
  });

  testWidgets('SliverGptMarkdown renders in an app with no Material', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(const CustomScrollView(slivers: [SliverGptMarkdown(_everything)])),
    );
    expect(tester.takeException(), isNull);
    expect(find.textContaining('todo', findRichText: true), findsOneWidget);
  });

  testWidgets('an existing Material is used, not wrapped again', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: GptMarkdown('- [ ] todo'))),
    );
    expect(tester.takeException(), isNull);
    expect(_builtBy(tester), isNot(isA<Material>()));
  });

  testWidgets('the surrounding text style is kept', (tester) async {
    const style = TextStyle(fontSize: 21, color: Color(0xFF123456));
    await tester.pumpWidget(
      _app(const DefaultTextStyle(style: style, child: GptMarkdown('plain'))),
    );
    final material = tester.widget<Material>(
      find
          .descendant(
            of: find.byType(GptMarkdown),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(material.textStyle, style);
  });
}
