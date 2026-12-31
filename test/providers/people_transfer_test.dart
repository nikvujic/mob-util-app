import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/core/app_info.dart';
import 'package:the_app/core/clock.dart';
import 'package:the_app/data/app_storage.dart';
import 'package:the_app/data/backup_files.dart';
import 'package:the_app/models/date_entry.dart';
import 'package:the_app/models/people.dart';
import 'package:the_app/models/people_layout.dart';
import 'package:the_app/providers/dates_provider.dart';
import 'package:the_app/providers/people_provider.dart';
import 'package:the_app/providers/people_transfer.dart';

import '../helpers.dart';

/// People as text (People's Export and Import): the people picked, the
/// relations between them and their places to each other; imported as
/// new people beside those already there.
void main() {
  ProviderContainer phone() {
    final c = ProviderContainer(overrides: [
      appStorageProvider.overrideWithValue(AppStorage.inMemory()),
      appVersionProvider.overrideWithValue('2.13.0 (166)'),
      backupFilesProvider.overrideWithValue(FakeBackupFiles()),
      clockProvider.overrideWithValue(() => DateTime(2026, 12, 4, 12)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  Person add(ProviderContainer c, String name,
      {double x = 0, double y = 0, PersonDate? birthday}) {
    final people = c.read(peopleProvider.notifier);
    final p =
        people.draft(x: x, y: y).copyWith(name: name, birthday: () => birthday);
    people.save(p);
    return c.read(peopleProvider).byId(p.id)!;
  }

  /// A family: Ana and Ivo, partners, Mia their child; Zoe a friend of
  /// Ana's.
  ({ProviderContainer c, Person ana, Person ivo, Person mia, Person zoe})
      family() {
    final c = phone();
    final ana = add(c, 'Ana',
        x: 500, y: 300, birthday: const PersonDate(day: 3, month: 4));
    final ivo = add(c, 'Ivo', x: 660, y: 300);
    final mia = add(c, 'Mia', x: 580, y: 560);
    final zoe = add(c, 'Zoe', x: 900, y: 300);
    final people = c.read(peopleProvider.notifier);
    expect(people.relate(RelationKind.partner, ana.id, ivo.id), isNull);
    expect(people.relate(RelationKind.parent, ana.id, mia.id), isNull);
    expect(people.relate(RelationKind.parent, ivo.id, mia.id), isNull);
    expect(people.relate(RelationKind.other, ana.id, zoe.id, label: 'Friend'),
        isNull);
    return (c: c, ana: ana, ivo: ivo, mia: mia, zoe: zoe);
  }

  test(
      'exported: who was picked, the relations between them only, places '
      'from their top left; no ids from here', () {
    final f = family();
    final people = [
      for (final id in [f.ana.id, f.ivo.id, f.mia.id])
        f.c.read(peopleProvider).byId(id)!
    ];
    final text = exportPeople(people, f.c.read(peopleProvider));
    expect(text, isNot(contains(f.ana.id)));
    final json = jsonDecode(text) as Map<String, dynamic>;
    expect(json['format'], peopleFormat);
    final read = parsePeople(text);
    expect(read.map((i) => i.person.name), ['Ana', 'Ivo', 'Mia']);
    expect(read.first.person.birthday, const PersonDate(day: 3, month: 4));
    expect(read.first.relations.map((r) => r.kind).toSet(),
        {RelationKind.partner, RelationKind.parent},
        reason: 'Zoe, not picked: her relation left out');
    expect([for (final i in read) (i.person.x, i.person.y)],
        [(0.0, 0.0), (160.0, 0.0), (80.0, 260.0)]);
  });

  test(
      'imported: new people (ids of their own), to the right of everyone '
      'here, as they stood; their relations; a birthday in Dates', () {
    final f = family();
    final all = f.c.read(peopleProvider).people;
    final text = exportPeople(all, f.c.read(peopleProvider));

    final c = phone();
    final here = add(c, 'Me', x: 100, y: 50);
    final ids = c.read(peopleProvider.notifier).importPeople(parsePeople(text));
    final book = c.read(peopleProvider);
    expect(book.people, hasLength(5));
    expect(ids.toSet().intersection(all.map((p) => p.id).toSet()), isEmpty);
    final ana = book.byId(ids[0])!, mia = book.byId(ids[2])!;
    expect(ana.name, 'Ana');
    final left = here.x + BoardSizes.columnStep + BoardSizes.familyGap;
    expect((ana.x, ana.y), (left, here.y));
    expect((mia.x, mia.y), (left + 80, here.y + 260));
    expect(book.parentsOf(mia.id).toSet(), {ids[0], ids[1]});
    final friend =
        book.relations.singleWhere((r) => r.kind == RelationKind.other);
    expect((friend.from, friend.to, friend.label), (ids[0], ids[3], 'Friend'));
    expect(c.read(datesProvider).byId(ana.dateId!)!.title, 'Ana');
  });

  test('imported, some left out: their relations with them', () {
    final f = family();
    final text =
        exportPeople(f.c.read(peopleProvider).people, f.c.read(peopleProvider));
    final c = phone();
    final read = parsePeople(text);
    c
        .read(peopleProvider.notifier)
        .importPeople([read[0], read[2]]); // Ana and Mia
    final book = c.read(peopleProvider);
    expect(book.people.map((p) => p.name), ['Ana', 'Mia']);
    expect(book.relations.single.kind, RelationKind.parent);
  });

  test('into an empty board: where it\'s looking', () {
    final c = phone();
    final ids = c
        .read(peopleProvider.notifier)
        .importPeople(parsePeople('{"people": [{"ref": "1", "name": "Ana"}]}'));
    final view = c.read(peopleProvider).view;
    final ana = c.read(peopleProvider).byId(ids.single)!;
    expect((ana.x, ana.y), (view.x, view.y));
  });

  test('says why when the text is no people', () {
    String why(String text) {
      try {
        parsePeople(text);
        return 'read';
      } on FormatException catch (e) {
        return e.message;
      }
    }

    expect(why('hello'), 'No people in the pasted text.');
    expect(why('{not json}'), "The pasted text isn't readable people.");
    expect(why('{"format": "the-app/recipes", "recipes": []}'),
        "The pasted text isn't people.");
    expect(why('{"people": [{"name": " "}]}'),
        'No people with a name in the pasted text.');
    expect(why('{"format": "the-app/people", "version": 9, "people": []}'),
        contains('newer version'));
    expect(why('Here:\n```json\n{"people": [{"name": "Ana"}]}\n```'), 'read');
  });

  test('years alone, and someone with no name but a date: out and in', () {
    final c = phone();
    add(c, 'Stevan', birthday: const PersonDate.yearOnly(1931));
    add(c, '', birthday: const PersonDate.yearOnly(1934));
    final people = c.read(peopleProvider);
    final read = parsePeople(exportPeople(people.people, people));
    expect([
      for (final i in read) (i.person.name, i.person.birthday)
    ], const [
      ('Stevan', PersonDate.yearOnly(1931)),
      ('', PersonDate.yearOnly(1934)),
    ]);
    final to = phone();
    to.read(peopleProvider.notifier).importPeople(read);
    expect(to.read(peopleProvider).people, hasLength(2));
    expect(to.read(datesProvider).dates, isEmpty,
        reason: 'no day to have there');
  });

  test('a relation to someone not in the text, or to themselves, dropped', () {
    final read = parsePeople('{"people": [{"ref": "a", "name": "Ana"}], '
        '"relations": [{"kind": "parent", "from": "a", "to": "b"}, '
        '{"kind": "sibling", "from": "a", "to": "a"}, '
        '{"kind": "pet", "from": "a", "to": "a"}]}');
    expect(read.single.relations, isEmpty);
  });

  test('notes are not exported, nor read from pasted text', () {
    final c = phone();
    final people = c.read(peopleProvider.notifier);
    final ana = people.draft().copyWith(name: 'Ana', note: 'Private');
    people.save(ana);
    final text =
        exportPeople(c.read(peopleProvider).people, c.read(peopleProvider));
    expect(text, isNot(contains('Private')));
    expect(text, isNot(contains('note')));
    final read = parsePeople('{"people": [{"name": "Ivo", "note": "Secret"}]}');
    expect(read.single.person.note, '');
  });

  group('Dates, after an import', () {
    List<DateEntry> dates(ProviderContainer c) => c.read(datesProvider).dates;

    test(
        'each birthday a Dates birthday of theirs, as one added by hand: '
        'yearly, reminded, the People icon; gone with them', () {
      final c = phone();
      final ids = c.read(peopleProvider.notifier).importPeople(
          parsePeople('{"people": [{"ref": "1", "name": "Ana", "birthday": '
              '{"day": 3, "month": 4, "year": 1990}}, '
              '{"ref": "2", "name": "Ivo"}]}'));
      final ana = c.read(peopleProvider).byId(ids[0])!;
      final date = dates(c).single;
      expect(ana.dateId, date.id);
      expect((
        date.title,
        date.type,
        date.day,
        date.month,
        date.year,
        date.yearly,
        date.personId
      ), (
        'Ana',
        DateType.birthday,
        3,
        4,
        1990,
        true,
        ana.id
      ));
      expect(date.reminders, DateReminder.defaults);
      expect(c.read(peopleProvider).byId(ids[1])!.dateId, isNull);

      c.read(peopleProvider.notifier).remove(ana.id);
      expect(dates(c), isEmpty);
    });

    test('kept out of Dates where they were: no date made', () {
      final c = phone();
      c.read(peopleProvider.notifier).importPeople(
          parsePeople('{"people": [{"name": "Ana", "inDates": false, '
              '"birthday": {"day": 3, "month": 4}}]}'));
      expect(dates(c), isEmpty);
      expect(c.read(peopleProvider).people.single.birthday, isNotNull);
    });

    test(
        'a birthday set by hand in Dates, by the same name and day: left '
        'as it is; theirs made of its own (as a quick-set birthday)', () {
      final c = phone();
      const mine = DateEntry(
          id: 'd1', title: 'Ana', type: DateType.birthday, day: 3, month: 4);
      c.read(datesProvider.notifier).replaceAll(DateBook(const [mine]));
      final ids = c.read(peopleProvider.notifier).importPeople(parsePeople(
          '{"people": [{"name": "Ana", "birthday": {"day": 3, "month": 4}}]}'));
      expect(dates(c), hasLength(2));
      expect(c.read(datesProvider).byId('d1')!.personId, isNull);
      expect(c.read(peopleProvider).byId(ids.single)!.dateId, isNot('d1'));
    });
  });
}
