import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/models/date_entry.dart';
import 'package:the_app/models/people.dart';
import 'package:the_app/models/people_layout.dart';
import 'package:the_app/providers/dates_provider.dart';
import 'package:the_app/providers/people_provider.dart';
import 'package:the_app/providers/people_transfer.dart';
import 'package:the_app/providers/preferences_provider.dart';
import 'package:the_app/widgets/people_avatar.dart';

import '../helpers.dart';

/// The People page (spec `docs/PEOPLE_SPEC.md`).
void main() {
  late ProviderContainer container;
  final now = DateTime(2026, 10, 27, 12);

  PeopleBook book() => container.read(peopleProvider);
  Person byName(String name) => book().people.firstWhere((p) => p.name == name);

  // Marko and Jelena, partners, Ana their daughter; Ivan on his own.
  final family = PeopleBook(
    people: const [
      Person(
          id: 'm',
          name: 'Marko',
          birthday: PersonDate(day: 12, month: 3, year: 1958),
          highlighted: true),
      Person(
          id: 'j',
          name: 'Jelena',
          gender: Gender.female,
          birthday: PersonDate(day: 3, month: 7, year: 1961),
          x: 160),
      Person(
          id: 'a',
          name: 'Ana',
          gender: Gender.female,
          birthday: PersonDate(day: 24, month: 10, year: 1995),
          x: 80,
          y: 260),
      Person(id: 'i', name: 'Ivan', x: 320, y: 0),
    ],
    relations: const [
      Relation(id: 'r1', kind: RelationKind.partner, from: 'm', to: 'j'),
      Relation(id: 'r2', kind: RelationKind.parent, from: 'm', to: 'a'),
      Relation(id: 'r3', kind: RelationKind.parent, from: 'j', to: 'a'),
    ],
    view: const BoardView(x: 80, y: 130),
  );

  Future<void> openPeople(WidgetTester tester,
      {PeopleBook? people, List<DateEntry> dates = const []}) async {
    container = await pumpApp(tester, clock: () => now, people: people);
    if (dates.isNotEmpty) {
      container.read(datesProvider.notifier).replaceAll(DateBook(dates));
    }
    await openTab(tester, 'Hub');
    await tester.tap(find.byTooltip('People'));
    await tester.pumpAndSettle();
  }

  Future<void> tapKey(WidgetTester tester, String key) async {
    // The edit form scrolls: rows further down aren't built till then.
    final form = find.byKey(const Key('personForm'));
    if (find.byKey(Key(key)).evaluate().isEmpty && form.evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(find.byKey(Key(key)), 80,
          scrollable: find
              .descendant(of: form, matching: find.byType(Scrollable))
              .first);
    }
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key(key)));
    await tester.pumpAndSettle();
  }

  testWidgets(
      'empty: says so; only Add; a new person named, kept, on the board, '
      'their info after Done', (tester) async {
    await openPeople(tester);
    expect(find.byKey(const Key('peopleEmpty')), findsOneWidget);
    expect(find.text('0 people'), findsOneWidget);
    expect(
        tester
            .widget<IconButton>(find.byKey(const Key('peopleOptions')))
            .onPressed,
        isNull);

    await tapKey(tester, 'peopleAdd');
    expect(find.text('New person'), findsOneWidget);
    expect(book().people, isEmpty, reason: 'not kept without a name');
    await tester.enterText(find.byKey(const Key('personName')), 'Ana P');
    await tester.pumpAndSettle();
    expect(byName('Ana P').gender, Gender.male);
    await tapKey(tester, 'personGender');
    await tester.tap(find.text('Female'));
    await tester.pumpAndSettle();
    expect(byName('Ana P').gender, Gender.female);
    expect(find.byKey(Key('person-${byName('Ana P').id}')), findsOneWidget);
    expect(find.text('Edit person'), findsOneWidget, reason: 'kept now');

    await tapKey(tester, 'personDone');
    expect(find.byKey(const Key('personInfo')), findsOneWidget);
    expect(find.byKey(const Key('personPanelTitle')), findsOneWidget);
    expect(tester.widget<Text>(find.byKey(const Key('personPanelTitle'))).data,
        'Ana P');
    await tapKey(tester, 'personClose');
    expect(find.text('1 person'), findsOneWidget);
  });

  testWidgets('a new person left without a name: nothing kept', (tester) async {
    await openPeople(tester);
    await tapKey(tester, 'peopleAdd');
    // Changed, but no name: still not kept.
    await tapKey(tester, 'personGender');
    await tester.tap(find.text('Female'));
    await tester.pumpAndSettle();
    expect(book().people, isEmpty);
    await tapKey(tester, 'personDone');
    expect(book().people, isEmpty);
    expect(find.byKey(const Key('peopleAdd')), findsOneWidget);
  });

  testWidgets(
      'a tap selects and centres on them: their info, their relations (a '
      'tap on one goes there); the empty board deselects', (tester) async {
    await openPeople(tester, people: family);
    await tester.tap(find.byKey(const Key('person-a')));
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(find.byKey(const Key('personPanelTitle'))).data,
        'Ana');
    expect(find.text('Born 24 October 1995 · 31'), findsOneWidget);
    expect(find.text('Father'), findsOneWidget);
    expect(find.text('Mother'), findsOneWidget);
    // Centred: her box in the middle of the board.
    final board = tester.getRect(find.byKey(const Key('peopleBoard')));
    final box = tester.getRect(find.byKey(const Key('person-a')));
    expect((box.center - board.center).distance, lessThan(2));
    expect(book().view.x, 80, reason: 'the view kept');
    expect(book().view.y, 260);

    await tapKey(tester, 'relation-m');
    expect(tester.widget<Text>(find.byKey(const Key('personPanelTitle'))).data,
        'Marko');
    expect(find.text('Daughter'), findsOneWidget);
    expect(find.text('Partner'), findsOneWidget);

    // The board above the panel, away from anyone.
    await tester.tapAt(board.topLeft + const Offset(10, 10));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('peopleAdd')), findsOneWidget);
  });

  testWidgets('a drag moves only them, near or far', (tester) async {
    await openPeople(tester, people: family);
    Offset at(String id) => Offset(byName(id).x, byName(id).y);
    final ivan = at('Ivan'), jelena = at('Jelena'), ana = at('Ana');
    await tester.drag(find.byKey(const Key('person-m')), const Offset(0, 500),
        touchSlopY: 0);
    await tester.pumpAndSettle();
    expect(at('Marko').dy, closeTo(500, 1));
    expect(at('Jelena'), jelena, reason: 'his partner stays');
    expect(at('Ana'), ana, reason: 'his daughter stays');
    expect(at('Ivan'), ivan);
  });

  testWidgets('dragging the empty board pans it; the view is kept',
      (tester) async {
    await openPeople(tester, people: family);
    final before = tester.getRect(find.byKey(const Key('person-i'))).center;
    final board = tester.getRect(find.byKey(const Key('peopleBoard')));
    await tester.dragFrom(
        board.bottomRight - const Offset(90, 20), const Offset(-100, -50));
    await tester.pumpAndSettle();
    final after = tester.getRect(find.byKey(const Key('person-i'))).center;
    expect(after.dx, closeTo(before.dx - 100, 25));
    expect(book().view.x, greaterThan(80));
    expect(byName('Ivan').x, 320, reason: 'nobody moved');
  });

  testWidgets(
      'edit: relations added (the picked one brought near), refused with '
      'why; removed', (tester) async {
    await openPeople(tester, people: family);
    await tester.tap(find.byKey(const Key('person-i')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personEdit');
    await tapKey(tester, 'addRelation');
    await tapKey(tester, 'pickPerson-a');
    await tester.tap(find.text('Partner'));
    await tester.pumpAndSettle();
    final r = book().relations.last;
    expect((r.kind, r.from, r.to), (RelationKind.partner, 'i', 'a'));

    await tapKey(tester, 'addRelation');
    expect(find.byKey(const Key('pickPerson-a')), findsNothing,
        reason: 'related already: not offered');
    await tapKey(tester, 'pickPerson-m');
    await tester.tap(find.text('Other…'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Kum');
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(book().relations.last.label, 'Kum');
    expect(find.text('Kum'), findsWidgets);

    await tester.tap(find.byTooltip('Remove relation').last);
    await tester.pumpAndSettle();
    expect(book().relations.any((r) => r.label == 'Kum'), isFalse);
  });

  Future<void> typeYear(WidgetTester tester, String year) async {
    await tester.enterText(find.byType(TextField).last, year);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
  }

  testWidgets(
      'added with no name, only the year of birth: kept, shown as Unnamed, '
      'not in Dates; its only date not taken away', (tester) async {
    await openPeople(tester);
    await tapKey(tester, 'peopleAdd');
    await tapKey(tester, 'personBirthYear');
    await typeYear(tester, '2031');
    expect(find.text('A year up to 2026, like 1931'), findsOneWidget);
    expect(book().people, isEmpty);
    await typeYear(tester, '1931');
    expect(book().people.single.birthday, const PersonDate.yearOnly(1931));
    expect(container.read(datesProvider).dates, isEmpty);
    expect(find.byKey(const Key('personYearKnown')), findsNothing);
    expect(find.byKey(const Key('personInDates')), findsNothing);

    await tapKey(tester, 'clearBirthday');
    expect(find.text('Give them a name first'), findsOneWidget);
    expect(book().people.single.birthday, isNotNull);

    await tapKey(tester, 'personDone');
    expect(find.text('Unnamed'), findsNWidgets(2), reason: 'box and panel');
    expect(find.text('Born 1931 · about 95'), findsOneWidget);
    expect(find.text('~95'), findsOneWidget);
  });

  testWidgets('added with no name, only the year of death', (tester) async {
    await openPeople(tester);
    await tapKey(tester, 'peopleAdd');
    await tapKey(tester, 'personDeceased');
    expect(book().people, isEmpty);
    await tapKey(tester, 'personDeathYear');
    await typeYear(tester, '1988');
    expect(book().people.single.diedOn, const PersonDate.yearOnly(1988));
    await tester.drag(
        find.byKey(const Key('personForm')), const Offset(0, 400));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personDeceased');
    expect(book().people.single.deceased, isTrue,
        reason: 'the only thing known of them');
    await tapKey(tester, 'personDone');
    expect(find.text('Died 1988'), findsOneWidget);
    expect(find.text('† Unnamed'), findsOneWidget);
  });

  testWidgets(
      'a full birthday made a year alone leaves Dates, asked first; the full '
      'date again, and it is back', (tester) async {
    await openPeople(tester, people: family);
    container.read(peopleProvider.notifier).save(byName('Ana'));
    await tester.tap(find.byKey(const Key('person-a')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personEdit');
    expect(container.read(datesProvider).dates, hasLength(1));
    await tapKey(tester, 'personBirthYear');
    await typeYear(tester, '1995');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(byName('Ana').birthday!.day, 24);
    await tapKey(tester, 'personBirthYear');
    await typeYear(tester, '1995');
    await tester.tap(find.text('Keep year'));
    await tester.pumpAndSettle();
    expect(byName('Ana').birthday, const PersonDate.yearOnly(1995));
    expect(container.read(datesProvider).dates, isEmpty);

    await tapKey(tester, 'personBirthYear'); // Set the full date
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(
        byName('Ana').birthday, const PersonDate(day: 1, month: 1, year: 1995));
    expect(container.read(datesProvider).dates, hasLength(1));
  });

  testWidgets('a third parent is refused, with why', (tester) async {
    await openPeople(tester, people: family);
    await tester.tap(find.byKey(const Key('person-a')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personEdit');
    await tapKey(tester, 'addRelation');
    await tapKey(tester, 'pickPerson-i');
    await tester.tap(find.text('Their parent'));
    await tester.pumpAndSettle();
    expect(find.text('They already have two parents'), findsOneWidget);
    expect(book().relations, hasLength(3));
  });

  testWidgets(
      'highlighted and deceased shown on the board; the age stops at '
      'death', (tester) async {
    await openPeople(tester, people: family);
    await tester.tap(find.byKey(const Key('person-j')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personEdit');
    await tapKey(tester, 'personDeceased');
    expect(byName('Jelena').deceased, isTrue);
    expect(find.text('† Jelena'), findsOneWidget);
    expect(find.byKey(const Key('personDiedOn')), findsOneWidget);
    await tapKey(tester, 'personHighlighted');
    expect(byName('Jelena').highlighted, isTrue);
  });

  testWidgets(
      'a birthday from Dates: its day copied, the original left; their own '
      "date there, locked, can't be deleted; kept out of Dates by a switch",
      (tester) async {
    await openPeople(tester, people: family, dates: const [
      DateEntry(
        id: 'd1',
        title: 'Ivan 🎂',
        type: DateType.birthday,
        day: 9,
        month: 4,
        year: 1990,
      ),
      DateEntry(
          id: 'd2', title: 'Exam', type: DateType.event, day: 1, month: 11),
    ]);
    await tester.tap(find.byKey(const Key('person-i')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personEdit');
    await tapKey(tester, 'birthdayFromDates');
    expect(find.byKey(const Key('freeBirthday-d2')), findsNothing,
        reason: 'birthdays only');
    await tapKey(tester, 'freeBirthday-d1');
    expect(byName('Ivan').birthday,
        const PersonDate(day: 9, month: 4, year: 1990));
    final original = container.read(datesProvider).byId('d1')!;
    expect((original.title, original.personId), ('Ivan 🎂', null),
        reason: 'left as it was');
    final ownId = byName('Ivan').dateId!;
    expect(container.read(datesProvider).byId(ownId)!.personId, 'i');
    expect(find.byKey(const Key('birthdayFromDates')), findsNothing);

    // The year let go.
    await tapKey(tester, 'personYearKnown');
    expect(byName('Ivan').birthday!.year, isNull);
    expect(container.read(datesProvider).byId(ownId)!.year, isNull);

    // In Dates: the People mark, the fields locked, no Delete.
    await tapKey(tester, 'personDone');
    await tester.pageBack(); // Ivan closed, the board
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Dates'));
    await tester.pumpAndSettle();
    expect(find.byKey(Key('datePerson-$ownId')), findsOneWidget);
    expect(find.byKey(const Key('datePerson-d1')), findsNothing);
    expect(find.text('Ivan 🎂'), findsOneWidget, reason: 'still there');
    await tester.tap(find.text('Ivan'));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('dateTitle'))).enabled,
        isFalse);
    expect(find.text('From People: edit it there'), findsOneWidget);
    expect(find.byKey(const Key('dateType-birthday')), findsNothing);
    expect(
        tester.widget<ActionChip>(find.byKey(const Key('dateDay'))).onPressed,
        isNull);
    expect(find.byKey(const Key('deleteDate')), findsNothing);
    // Its year known is People's too.
    expect(
        tester
            .widget<SwitchListTile>(find.byKey(const Key('dateYearKnown')))
            .onChanged,
        isNull);
  });

  testWidgets(
      'Show in Dates off takes the birthday out of '
      'Dates, kept here; on again puts it back', (tester) async {
    await openPeople(tester, people: family);
    await tester.tap(find.byKey(const Key('person-i')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personEdit');
    await tapKey(tester, 'personBirthday');
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    final own = byName('Ivan').dateId!;
    expect(
        tester
            .widget<SwitchListTile>(find.byKey(const Key('personInDates')))
            .value,
        isTrue);

    await tapKey(tester, 'personInDates');
    expect(find.text('Remove from Dates?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(container.read(datesProvider).byId(own), isNotNull);

    await tapKey(tester, 'personInDates');
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(container.read(datesProvider).byId(own), isNull);
    expect(byName('Ivan').birthday, isNotNull);
    expect(byName('Ivan').inDates, isFalse);

    await tapKey(tester, 'personInDates');
    expect(container.read(datesProvider).dates.single.personId, 'i');
  });

  testWidgets(
      'Tidy, from the options, asks first and moves everyone; no toast '
      'after', (tester) async {
    await openPeople(tester, people: family);
    await tapKey(tester, 'peopleOptions');
    await tapKey(tester, 'choice-tidy');
    expect(find.textContaining('your own placing is lost'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(byName('Ivan').x, 320);

    await tapKey(tester, 'peopleOptions');
    await tapKey(tester, 'choice-tidy');
    await tester.tap(find.text('Tidy'));
    await tester.pumpAndSettle();
    final at = tidyLayout(family);
    expect((byName('Ivan').x, byName('Ivan').y), at['i']);
    expect((byName('Ana').x, byName('Ana').y), at['a']);
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('Find: a name searched, picked, selected', (tester) async {
    await openPeople(tester, people: family);
    await tapKey(tester, 'peopleFind');
    await tester.enterText(find.byKey(const Key('pickPersonSearch')), 'iv');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pickPerson-m')), findsNothing);
    await tapKey(tester, 'pickPerson-i');
    expect(tester.widget<Text>(find.byKey(const Key('personPanelTitle'))).data,
        'Ivan');
  });

  testWidgets('deleted, asked first; no Undo toast after', (tester) async {
    await openPeople(tester, people: family);
    await tester.tap(find.byKey(const Key('person-a')));
    await tester.pumpAndSettle();
    await tapKey(tester, 'personEdit');
    await tapKey(tester, 'deletePerson');
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(book().byId('a'), isNull);
    expect(book().relations, hasLength(1));
    expect(find.byKey(const Key('peopleAdd')), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });

  group('board details', () {
    Future<void> select(WidgetTester tester, String id) async {
      await tester.tap(find.byKey(Key('person-$id')));
      await tester.pumpAndSettle();
    }

    testWidgets('highlighted: the same size as anyone', (tester) async {
      await openPeople(tester, people: family);
      expect(tester.getSize(find.byKey(const Key('person-m'))),
          tester.getSize(find.byKey(const Key('person-i'))));
    });

    testWidgets(
        'a pinch, one finger lifted, the other moved on: no jump, and '
        'nobody grabbed', (tester) async {
      await openPeople(tester, people: family);
      final board = tester.getRect(find.byKey(const Key('peopleBoard')));
      final marko = tester.getRect(find.byKey(const Key('person-m'))).center;
      // One finger on the empty board, the other on Marko.
      final a =
          await tester.startGesture(board.bottomRight - const Offset(30, 30));
      final b = await tester.startGesture(marko, pointer: 2);
      await tester.pump();
      await a.moveBy(const Offset(20, 0));
      await b.moveBy(const Offset(-20, 0));
      await tester.pump();
      await b.up();
      await tester.pump();
      final before = tester.getRect(find.byKey(const Key('person-i'))).center;
      await a.moveBy(const Offset(0, 4));
      await tester.pump();
      await a.moveBy(const Offset(0, 4));
      await tester.pump();
      final after = tester.getRect(find.byKey(const Key('person-i'))).center;
      expect((after - before).distance, lessThan(20),
          reason: 'pans from where the finger is');
      await a.up();
      await tester.pumpAndSettle();
      expect((byName('Marko').x, byName('Marko').y), (0.0, 0.0),
          reason: 'not dragged');
    });

    testWidgets(
        'the main person: set in Edit, starred; the options center on them '
        'and highlight their family', (tester) async {
      await openPeople(tester, people: family);
      await tapKey(tester, 'peopleOptions');
      await tapKey(tester, 'choice-main');
      expect(find.text('No main person yet: set one in Edit'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();

      await select(tester, 'a');
      await tapKey(tester, 'personEdit');
      await tapKey(tester, 'personMain');
      expect(book().mainId, 'a');
      await tapKey(tester, 'personDone');
      expect(find.byKey(const Key('mainStar')), findsOneWidget);
      // On the box's corner, not the face's.
      final star = tester.getRect(find.byKey(const Key('mainStar')));
      final mainBox = tester.getRect(find.byKey(const Key('person-a')));
      expect(star.center.dx, greaterThan(mainBox.right - 12));
      expect(star.center.dy, lessThan(mainBox.top + 12));
      await tapKey(tester, 'personClose');

      await tapKey(tester, 'peopleOptions');
      await tapKey(tester, 'choice-family');
      expect(book().highlightFamily, isTrue);
      expect(book().familyShown, {'m', 'j', 'a'});
      await tapKey(tester, 'peopleOptions');
      expect(find.text('Stop highlighting family'), findsOneWidget);
      await tapKey(tester, 'choice-main');
      final board = tester.getRect(find.byKey(const Key('peopleBoard')));
      final box = tester.getRect(find.byKey(const Key('person-a')));
      expect((box.center - board.center).distance, lessThan(2));
    });

    testWidgets(
        'edit: back asks; Discard puts it all back (birthday and its date '
        'too); Done asks nothing', (tester) async {
      await openPeople(tester, people: family);
      await select(tester, 'm');
      await tapKey(tester, 'personEdit');
      await tester.enterText(find.byKey(const Key('personName')), 'Mark');
      await tester.pumpAndSettle();
      await tapKey(tester, 'personBirthday');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final dateId = byName('Mark').dateId!;
      expect(container.read(datesProvider).byId(dateId), isNotNull);

      // Out of the name field first, then asked.
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Save changes?'), findsOneWidget);
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(book().byId('m')!.name, 'Marko');
      expect(book().byId('m')!.dateId, isNull);
      expect(container.read(datesProvider).byId(dateId), isNull);
      expect(find.byKey(const Key('personInfo')), findsOneWidget);

      await tapKey(tester, 'personEdit');
      await tester.enterText(find.byKey(const Key('personName')), 'Mark');
      await tester.pumpAndSettle();
      await tapKey(tester, 'personDone');
      expect(find.text('Save changes?'), findsNothing);
      expect(book().byId('m')!.name, 'Mark');
    });

    testWidgets('a new person discarded is gone', (tester) async {
      await openPeople(tester, people: family);
      await tapKey(tester, 'peopleAdd');
      await tester.enterText(find.byKey(const Key('personName')), 'Zoe');
      await tester.pumpAndSettle();
      expect(book().people, hasLength(5));
      await tapKey(tester, 'personDiscard');
      expect(book().people, hasLength(4));
      expect(find.byKey(const Key('peopleAdd')), findsOneWidget);
    });

    testWidgets(
        'a birthday removed only after asking, its date with it; one made '
        'here has the usual reminders', (tester) async {
      await openPeople(tester, people: family);
      await select(tester, 'i');
      await tapKey(tester, 'personEdit');
      await tapKey(tester, 'personBirthday');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      final dateId = byName('Ivan').dateId!;
      expect(container.read(datesProvider).byId(dateId)!.reminders,
          DateReminder.defaults);

      await tapKey(tester, 'clearBirthday');
      expect(find.textContaining('Their birthday in Dates goes too'),
          findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(byName('Ivan').birthday, isNotNull);
      await tapKey(tester, 'clearBirthday');
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(byName('Ivan').birthday, isNull);
      expect(container.read(datesProvider).byId(dateId), isNull);
    });

    testWidgets('the birthdays from Dates scroll', (tester) async {
      await openPeople(tester, people: family, dates: [
        for (var i = 0; i < 20; i++)
          DateEntry(
              id: 'b$i',
              title: 'Friend $i',
              type: DateType.birthday,
              day: 1 + i,
              month: 5),
      ]);
      await select(tester, 'i');
      await tapKey(tester, 'personEdit');
      await tapKey(tester, 'birthdayFromDates');
      final list = find.byKey(const Key('freeBirthdays'));
      await tester.scrollUntilVisible(
          find.byKey(const Key('freeBirthday-b19')), 80,
          scrollable:
              find.descendant(of: list, matching: find.byType(Scrollable)));
      await tester.ensureVisible(find.byKey(const Key('freeBirthday-b19')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('freeBirthday-b19')));
      await tester.pumpAndSettle();
      expect(byName('Ivan').birthday!.day, 20);
    });

    testWidgets(
        'the note: last, written on its own page (Markdown); Done keeps, '
        'back asks and Discard puts it back; hidden by the setting',
        (tester) async {
      await openPeople(tester, people: family);
      await select(tester, 'm');
      Future<void> toNote() =>
          tester.scrollUntilVisible(find.byKey(const Key('personInfoEnd')), 80,
              scrollable: find
                  .descendant(
                      of: find.byKey(const Key('personInfo')),
                      matching: find.byType(Scrollable))
                  .first);
      await toNote();
      expect(find.text('Nothing written yet'), findsOneWidget);
      await tapKey(tester, 'personNoteEdit');
      await tester.enterText(
          find.byKey(const Key('personNoteField')), '**Likes** fishing');
      await tester.pumpAndSettle();
      expect(book().byId('m')!.note, '**Likes** fishing');
      await tester.tap(find.byTooltip('Done'));
      await tester.pumpAndSettle();
      await toNote();
      expect(find.byKey(const Key('personNote')), findsOneWidget);

      await tapKey(tester, 'personNoteEdit');
      await tester.enterText(find.byKey(const Key('personNoteField')), 'x');
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      if (find.text('Save changes?').evaluate().isEmpty) {
        await tester.pageBack(); // out of the field first
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(book().byId('m')!.note, '**Likes** fishing');

      container.read(preferencesProvider.notifier).setHidePeopleNotes(true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('personNote')), findsNothing);
      expect(find.byKey(const Key('personNoteEdit')), findsNothing);
    });

    testWidgets('viewing, a swipe down on the name closes the panel',
        (tester) async {
      await openPeople(tester, people: family);
      await select(tester, 'i');
      await tester.drag(
          find.byKey(const Key('personPanelTitle')), const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('peopleAdd')), findsOneWidget);
    });

    testWidgets('zoomed out: names larger, faces smaller; no overflow',
        (tester) async {
      await openPeople(tester,
          people: family.copyWith(
            people: [
              for (final p in family.people)
                p.id == 'i' ? p.copyWith(name: 'Ivan Petrovic') : p,
            ],
            view: const BoardView(x: 80, y: 130, zoom: 0.3),
          ));
      double nameSize() => tester
          .widget<Text>(find.descendant(
              of: find.byKey(const Key('person-i')),
              matching: find.text('Ivan Petrovic')))
          .style!
          .fontSize!;
      expect(nameSize(), greaterThan(12.5),
          reason: "larger than at 100%, its longest word still fitting");
      expect(tester.takeException(), isNull);
      // The face not dwarfed by the name (most of its 78 board
      // units); a first and last name shown whole.
      final box = tester.getRect(find.byKey(const Key('person-i')));
      final face = tester.getRect(find.descendant(
          of: find.byKey(const Key('person-i')),
          matching: find.byType(PeopleAvatar)));
      expect(face.width / box.width * BoardSizes.boxWidth, greaterThan(60));
      final name = tester.renderObject<RenderParagraph>(find.descendant(
          of: find.byKey(const Key('person-i')),
          matching: find.text('Ivan Petrovic')));
      expect(name.didExceedMaxLines, isFalse);
    });

    testWidgets(
        'the zoom handle: pulled down zooms out, up zooms in; a tap goes '
        'back to 100%; the view kept', (tester) async {
      await openPeople(tester, people: family);
      final handle = find.byKey(const Key('peopleZoom'));
      await tester.drag(handle, const Offset(0, 120));
      await tester.pumpAndSettle();
      expect(book().view.zoom, lessThan(0.5));
      await tester.drag(handle, const Offset(0, -200));
      await tester.pumpAndSettle();
      expect(book().view.zoom, greaterThan(1));
      await tester.tap(handle);
      await tester.pumpAndSettle();
      expect(book().view.zoom, 1);
      expect(find.text('100%'), findsOneWidget);
    });

    testWidgets(
        'moved, they spring: a little past the spot, then back; squashed '
        'the way they go, round again once still', (tester) async {
      await openPeople(tester, people: family);
      Rect ivan() => tester.getRect(find.byKey(const Key('person-i')));
      final start = ivan().center.dx;
      container.read(peopleProvider.notifier).move({'i': (420, 0)});
      var furthest = start;
      var squashed = false;
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        furthest = math.max(furthest, ivan().center.dx);
        final t = tester.widget<Transform>(find
            .descendant(
                of: find.byKey(const Key('person-i')),
                matching: find.byType(Transform))
            .first);
        if (t.transform != Matrix4.identity()) squashed = true;
      }
      await tester.pumpAndSettle();
      final end = ivan().center.dx;
      expect(end - start, closeTo(100, 1));
      expect(furthest, greaterThan(end + 3), reason: 'past it, then back');
      expect(squashed, isTrue);
      final t = tester.widget<Transform>(find
          .descendant(
              of: find.byKey(const Key('person-i')),
              matching: find.byType(Transform))
          .first);
      expect(t.transform, Matrix4.identity());
    });

    testWidgets(
        'a double tap held and moved zooms: down in, up out; two taps far '
        'apart in time a pan; nobody moved', (tester) async {
      await openPeople(tester, people: family);
      final board = tester.getRect(find.byKey(const Key('peopleBoard')));
      final spot = board.topLeft + const Offset(30, 30);
      var t = const Duration(seconds: 10);
      // A tap, then [gap] later a finger held and moved [by] in steps.
      Future<void> tapThenDrag(Duration gap, Offset by) async {
        final first = await tester.createGesture();
        await first.down(spot, timeStamp: t);
        await first.up(timeStamp: t += const Duration(milliseconds: 60));
        await tester.pump(gap);
        final g = await tester.createGesture();
        await g.down(spot, timeStamp: t += gap);
        for (var i = 0; i < 10; i++) {
          await g.moveBy(by / 10,
              timeStamp: t += const Duration(milliseconds: 16));
          await tester.pump(const Duration(milliseconds: 16));
        }
        await g.up(timeStamp: t += const Duration(milliseconds: 16));
        await tester.pumpAndSettle();
        t += const Duration(seconds: 2);
      }

      await tapThenDrag(
          const Duration(milliseconds: 100), const Offset(0, 100));
      expect(book().view.zoom, greaterThan(1.5));
      expect(byName('Ivan').x, 320);
      await tapThenDrag(
          const Duration(milliseconds: 100), const Offset(0, -200));
      expect(book().view.zoom, lessThan(1));
      final zoom = book().view.zoom;
      await tapThenDrag(
          const Duration(milliseconds: 600), const Offset(0, 100));
      expect(book().view.zoom, zoom, reason: 'too slow: a pan');
    });
  });

  testWidgets(
      'drawn over by the phone\'s navigation bar (edge to edge), '
      'its bottom bar keeps its height, above it', (tester) async {
    tester.view.padding = const FakeViewPadding(bottom: 144); // 48 dp
    tester.view.viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await openPeople(tester, people: family);
    final add = tester.getRect(find.byKey(const Key('peopleAdd')));
    final screen = tester.getSize(find.byType(MaterialApp));
    expect(add.height, greaterThanOrEqualTo(36), reason: 'not squashed');
    expect(add.bottom, lessThanOrEqualTo(screen.height - 48),
        reason: 'above the navigation bar');
  });

  testWidgets(
      'back with someone open closes them (the board again), then leaves '
      'the page', (tester) async {
    await openPeople(tester, people: family);
    await tester.tap(find.byKey(const Key('person-a')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('personHeader')), findsOneWidget);
    await pressBack(tester);
    expect(find.byKey(const Key('personHeader')), findsNothing,
        reason: 'closed');
    expect(appBarTitle('People'), findsOneWidget, reason: 'still on People');
    await pressBack(tester);
    expect(appBarTitle('People'), findsNothing, reason: 'out of People');
  });

  group('export / import', () {
    String? clipboard;
    setUp(() {
      clipboard = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard = (call.arguments as Map)['text'] as String;
        }
        if (call.method == 'Clipboard.getData') {
          return clipboard == null ? null : {'text': clipboard};
        }
        return null;
      });
    });
    tearDown(() => TestDefaultBinaryMessengerBinding
        .instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null));

    testWidgets(
        'the last options, under Tidy, Import first; export: the picked ones copied, with '
        'the relations between them', (tester) async {
      await openPeople(tester, people: family);
      await tapKey(tester, 'peopleOptions');
      double top(String key) => tester.getTopLeft(find.byKey(Key(key))).dy;
      expect(top('choice-tidy'), lessThan(top('choice-import')));
      expect(top('choice-import'), lessThan(top('choice-export')));
      await tapKey(tester, 'choice-export');
      expect(find.text('Export which people?'), findsOneWidget);
      expect(find.text('Copy 4 people'), findsOneWidget);
      await tester.tap(find.byKey(const Key('transferItem-3'))); // Ivan
      await tester.pump();
      await tester.tap(find.byKey(const Key('transferGo')));
      await tester.pumpAndSettle();
      expect(find.text('Copied 3 people'), findsOneWidget);
      final read = parsePeople(clipboard!);
      expect(read.map((i) => i.person.name), ['Marko', 'Jelena', 'Ana']);
      expect(read.first.relations, hasLength(3));
    });

    testWidgets(
        'import: the paste field first; then the people, added beside '
        'those here, related as they were', (tester) async {
      await openPeople(tester, people: family);
      await tapKey(tester, 'peopleOptions');
      await tapKey(tester, 'choice-import');
      expect(find.text('Paste people to import'), findsOneWidget);
      await tester.enterText(
          find.byKey(const Key('transferPaste')),
          '{"format": "the-app/people", "version": 1, "people": ['
          '{"ref": "1", "name": "Petar", "birthday": {"day": 5, "month": 6}}, '
          '{"ref": "2", "name": "Ivan"}], '
          '"relations": [{"kind": "sibling", "from": "1", "to": "2"}]}');
      await tester.pump();
      await tester.tap(find.byKey(const Key('transferPasteGo')));
      await tester.pumpAndSettle();
      expect(find.text('Import which people?'), findsOneWidget);
      expect(find.textContaining('Born 5 June'), findsOneWidget);
      expect(find.text('Import 1 person'), findsOneWidget,
          reason: 'Ivan, a name already here, unpicked');
      await tester.tap(find.byKey(const Key('transferAll')));
      await tester.pump();
      expect(find.text('Import 2 people'), findsOneWidget);
      await tester.tap(find.byKey(const Key('transferGo')));
      await tester.pumpAndSettle();
      expect(book().people, hasLength(6));
      final petar = byName('Petar');
      expect(petar.x, greaterThan(320));
      expect(
          book().relations.where(
              (r) => r.kind == RelationKind.sibling && r.from == petar.id),
          hasLength(1));
      expect(container.read(datesProvider).dates.map((d) => d.title),
          contains('Petar'));
    });
  });
}
