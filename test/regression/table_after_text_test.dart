/// A pipe table straight under a line of text is a table.
///
/// Models often write a title or an introduction and start the table on the
/// next line, with no blank line in between. The paragraph took the header,
/// the delimiter row and every body row as its own lines, so the reader saw
/// raw pipes.
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpt_markdown/plusparse/plusparse.dart';

import '../utils/test_helpers.dart';

void main() {
  /// The paragraph's text and the table's header under it.
  void expectTextThenTable(List<MdNode> blocks, String text) {
    expect(blocks, hasLength(2));
    final paragraph = blocks.first as MdParagraph;
    expect((paragraph.children.single as MdText).text, text);
    final table = blocks.last as MdTable;
    expect(table.header.cells, hasLength(2));
    expect(table.rows, hasLength(1));
  }

  testWidgets('renders as a table under its introduction', (tester) async {
    await pumpMarkdown(tester, 'Results:\n| a | b |\n|---|---|\n| 1 | 2 |');
    expect(find.textContaining('Results:', findRichText: true), findsOneWidget);
    expect(find.textContaining('|', findRichText: true), findsNothing);
    for (final cell in const ['a', 'b', '1', '2']) {
      expect(
        find.descendant(
          of: find.byType(Table),
          matching: find.text(cell, findRichText: true),
        ),
        findsOneWidget,
      );
    }
  });

  test('with and without outer pipes', () {
    for (final table in const [
      '| a | b |\n|---|---|\n| 1 | 2 |',
      'a | b\n:-- | --:\n1 | 2',
    ]) {
      expectTextThenTable(
        Plusparse.parse('Results:\n$table').children,
        'Results:',
      );
    }
  });

  test('only the last line above the delimiter row is the header', () {
    expectTextThenTable(
      Plusparse.parse('one\ntwo | x\na | b\n---|---\n1 | 2').children,
      'one\ntwo | x',
    );
  });

  test('inside a quote and a list item', () {
    final quote = Plusparse.parse(
      '> Results:\n> | a | b |\n> |---|---|\n> | 1 | 2 |',
    ).children.single;
    expectTextThenTable((quote as MdBlockQuote).children, 'Results:');

    final list = Plusparse.parse(
      '1. Results:\n   | a | b |\n   |---|---|\n   | 1 | 2 |\n2. next',
    ).children.single;
    final items = (list as MdOrderedList).items;
    expect(items, hasLength(2));
    expect(items.first.children.last, isA<MdTable>());
  });

  test('text that is not a table stays text', () {
    for (final source in const [
      // No delimiter row.
      'either a | b\nor c | d',
      // A delimiter row with another number of cells, as on GitHub.
      'Results:\na | b | c\n---|---\n1 | 2',
      // Indented four or more, a line only continues the paragraph.
      'Results:\n    | a | b |\n    |---|---|',
      'Results:\n| a | b |\n    |---|---|',
    ]) {
      expect(
        Plusparse.parse(source).children.single,
        isA<MdParagraph>(),
        reason: source,
      );
    }
  });
}
