import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/providers/notes_provider.dart';
import 'package:the_app/widgets/markdown_text.dart';

import '../helpers.dart';

/// Held on an empty row (or on spaces), a note gives a cursor there and
/// Paste: it picked the row's line break, two handles on one spot, and
/// Paste then went in place of the break, joining the rows.
void main() {
  String? clipboard;
  setUp(() {
    clipboard = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
      switch (call.method) {
        case 'Clipboard.setData':
          clipboard = (call.arguments as Map)['text'] as String;
        case 'Clipboard.getData':
          return clipboard == null ? null : {'text': clipboard};
        case 'Clipboard.hasStrings':
          return {'value': clipboard != null};
      }
      return null;
    });
  });
  tearDown(() => TestDefaultBinaryMessengerBinding
      .instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, null));

  late TextEditingController controller;
  late RenderEditable editable;

  Future<void> open(WidgetTester tester, String content) async {
    final container = await pumpApp(tester);
    container
        .read(notesProvider.notifier)
        .addNote(title: 'Note', content: content);
    await tester.pump();
    await tester.tap(find.text('Note'));
    await tester.pumpAndSettle();
    editable = tester.allRenderObjects.whereType<RenderEditable>().last;
    controller = tester
        .widget<TextField>(find.byKey(const Key('noteContentField')))
        .controller!;
  }

  Future<void> holdAt(WidgetTester tester, int offset) async {
    final caret = editable.getLocalRectForCaret(TextPosition(offset: offset));
    await tester.longPressAt(
        editable.localToGlobal(caret.center + const Offset(20, 0)));
    await tester.pumpAndSettle();
  }

  List<String?> menu() => find
      .descendant(
          of: find.byType(AdaptiveTextSelectionToolbar),
          matching: find.byType(Text))
      .evaluate()
      .map((e) => (e.widget as Text).data)
      .toList();

  testWidgets(
      'held on the empty row under a heading: a cursor there (one handle) '
      'and Paste; the copied checklist goes in as its rows, none joined',
      (tester) async {
    const content = '# Groceries\n\n- [ ] bread\n\nend';
    await open(tester, content);
    // Copied from the same note: its checklist row.
    clipboard = '- [ ] milk\n- [x] eggs';
    final row = content.indexOf('\n\n') + 1;
    await holdAt(tester, row);
    expect(controller.selection, TextSelection.collapsed(offset: row));
    expect(menu(), contains('Paste'));
    expect(menu(), isNot(contains('Cut')), reason: 'nothing picked to cut');
    await tester.tap(find.text('Paste'));
    await tester.pumpAndSettle();
    expect(controller.text,
        '# Groceries\n- [ ] milk\n- [x] eggs\n- [ ] bread\n\nend',
        reason: 'on the empty row; the heading and bread on rows of their own');
  });

  testWidgets('held on spaces: a cursor too, Paste', (tester) async {
    const content = 'Title\n   \nmore';
    await open(tester, content);
    clipboard = 'x';
    await holdAt(tester, 7);
    expect(controller.selection.isCollapsed, isTrue);
    expect(controller.selection.start, inInclusiveRange(6, 9));
    expect(menu(), contains('Paste'));
  });

  testWidgets('held on a word: still picks the word', (tester) async {
    const content = 'Title\n\nhello world';
    await open(tester, content);
    await holdAt(tester, content.indexOf('world') + 1);
    expect(controller.selection.textInside(controller.text), 'world');
  });

  test(
      'the controller: a blank-only selection becomes a cursor at its start; '
      'all of the text, or a change to the text, left as it is', () {
    final c = MarkdownEditingController(text: 'a\n\nb  c');
    c.selection = const TextSelection(baseOffset: 2, extentOffset: 3);
    expect(c.selection, const TextSelection.collapsed(offset: 2));
    c.selection = const TextSelection(baseOffset: 5, extentOffset: 6);
    expect(c.selection, const TextSelection.collapsed(offset: 5));
    c.selection = const TextSelection(baseOffset: 0, extentOffset: 3);
    expect(c.selection.isCollapsed, isFalse, reason: 'has a letter');

    final blank = MarkdownEditingController(text: '\n\n');
    blank.selection = const TextSelection(baseOffset: 0, extentOffset: 2);
    expect(blank.selection.isCollapsed, isFalse, reason: 'Select all');

    c.value = const TextEditingValue(
        text: 'a\n\n\nb  c',
        selection: TextSelection(baseOffset: 2, extentOffset: 3));
    expect(c.selection.isCollapsed, isFalse,
        reason: 'the text changed with it: left as set');
  });
}
