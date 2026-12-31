// Every data format the app has ever written must stay readable, so an
// update can never lose a user's data. The files in test/fixtures/ are
// frozen copies of real output; see test/fixtures/README.md.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/data/app_storage.dart';
import 'package:the_app/models/app_section.dart';
import 'package:the_app/data/backup.dart';
import 'package:the_app/models/planner_pin.dart';
import 'package:the_app/models/planner_task.dart';
import 'package:the_app/models/counter.dart';
import 'package:the_app/models/document_item.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/models/medicine.dart';
import 'package:the_app/models/hub_tool.dart';
import 'package:the_app/models/recipe.dart';
import 'package:the_app/models/routine.dart';
import 'package:the_app/models/shop_item.dart';
import 'package:the_app/models/subscription.dart';
import 'package:the_app/models/packing.dart';
import 'package:the_app/models/people.dart';
import 'package:the_app/models/date_entry.dart';
import 'package:the_app/models/todo_item.dart';
import 'package:the_app/models/pip_life.dart';
import 'package:the_app/providers/notes_provider.dart';

void main() {
  const password = 'fixture password';

  /// A scratch copy of a fixture folder (loading may move files aside).
  Directory copyOf(String path) {
    final dir = Directory.systemTemp.createTempSync('compat');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final f in Directory(path).listSync().whereType<File>()) {
      f.copySync('${dir.path}/${f.uri.pathSegments.last}');
    }
    return dir;
  }

  group('v1', () {
    test('app data loads completely', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v1/storage'),
      );

      final notes = storage.initialNotes;
      expect(notes.map((n) => n.title), ['Groceries', 'Untitled']);
      expect(notes.first.content, 'milk\neggs\nčaj, ćevapi 🥙');
      expect(notes.first.modifiedAt, DateTime.utc(2026, 10, 8, 7, 30));
      // Local time without a zone, as the app writes it.
      expect(notes.last.modifiedAt, DateTime(2026, 10, 7, 21, 16, 30, 500));

      expect(
        storage.initialShopItems.map((i) => '${i.name}:${i.toBuy}'),
        ['Milk:true', 'Coffee:false'],
      );

      final verifier = storage.initialMasterPassword!;
      expect(await verifier.unlock(password), isNotNull);
      expect(await verifier.unlock('wrong'), isNull);
      // v1 master passwords had no data key; it's added on first unlock.
      expect(verifier.hasDataKey, isFalse);
    });

    test('nothing was moved aside as unreadable', () async {
      final dir = copyOf('test/fixtures/v1/storage');
      await AppStorage.open(directory: dir);
      final names = dir.listSync().map((f) => f.uri.pathSegments.last);
      expect(names.where((n) => n.contains('corrupt')), isEmpty);
    });

    test('plain backup restores', () {
      final file = BackupFile.parse(
        File('test/fixtures/v1/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.notes, hasLength(2));
      expect(file.backup.shopItems, hasLength(2));
    });

    test('encrypted backup opens with its password', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v1/backup-encrypted.json').readAsStringSync(),
      ) as EncryptedBackupFile;
      final backup = await file.open(password);
      expect(backup!.notes.first.title, 'Groceries');
      expect(await file.open('wrong'), isNull);
    });
  });

  group('v2', () {
    test('app data loads completely; the locked note opens', () async {
      final dir = copyOf('test/fixtures/v2/storage');
      final storage = await AppStorage.open(directory: dir);
      expect(
        dir.listSync().map((f) => f.uri.pathSegments.last),
        isNot(contains(contains('corrupt'))),
      );

      final notes = storage.initialNotes;
      expect(notes.map((n) => n.title), ['Groceries', 'Bank 🔒']);
      expect(notes.first.isLocked, isFalse);
      expect(notes.first.content, 'milk\neggs\nčaj, ćevapi 🥙');
      final locked = notes.last;
      expect(locked.isLocked, isTrue);
      expect(locked.content, isEmpty);
      expect(locked.modifiedAt, DateTime(2026, 10, 7, 21, 16, 30, 500));

      expect(
        storage.initialShopItems.map((i) => '${i.name}:${i.toBuy}'),
        ['Milk:true', 'Coffee:false'],
      );
      expect(
        storage.initialPlannerTasks.map((t) => (t.title, t.day, t.done)),
        [
          ('Gym 🏋️', DateTime(2026, 10, 12), true),
          ('Zubar (dentist)', DateTime(2026, 10, 13), false),
        ],
      );
      expect(
        storage.initialCounters.map((c) => (c.name, c.value)),
        [('Sklekovi (push-ups)', 42), ('Score', -3)],
      );

      final verifier = storage.initialMasterPassword!;
      final passwordKey = (await verifier.unlock(password))!;
      final dataKey = (await verifier.unwrapDataKey(passwordKey))!;
      expect(
        await NotesNotifier(storage).readContent(locked, dataKey),
        'PIN 4711\nšifra: žuta ćuprija',
      );
    });

    /// The locked note of a v2 backup opens with the key in its record.
    Future<void> expectLockedNoteOpens(Backup backup) async {
      final record = backup.masterPassword!;
      final dataKey = (await record.unwrapDataKey(
        (await record.unlock(password))!,
      ))!;
      final locked = backup.notes.singleWhere((n) => n.isLocked);
      expect(
        await NotesNotifier.openContent(locked, dataKey),
        'PIN 4711\nšifra: žuta ćuprija',
      );
    }

    test('plain backup restores; its locked note opens', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v2/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.notes.map((n) => n.title), ['Groceries', 'Bank 🔒']);
      expect(file.backup.shopItems, hasLength(2));
      await expectLockedNoteOpens(file.backup);
    });

    test('encrypted backup opens; its locked note opens', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v2/backup-encrypted.json').readAsStringSync(),
      ) as EncryptedBackupFile;
      expect(await file.open('wrong'), isNull);
      await expectLockedNoteOpens((await file.open(password))!);
    });
  });

  group('v3', () {
    Future<void> expectComplete(Backup backup) async {
      expect(backup.notes.map((n) => n.title), ['Groceries', 'Bank 🔒']);
      expect(backup.shopItems, hasLength(2));
      expect(
        backup.plannerTasks.map((t) => (t.title, t.day, t.done)),
        [
          ('Gym 🏋️', DateTime(2026, 10, 12), true),
          ('Zubar (dentist)', DateTime(2026, 10, 13), false),
        ],
      );
      final record = backup.masterPassword!;
      final dataKey = (await record.unwrapDataKey(
        (await record.unlock(password))!,
      ))!;
      expect(
        await NotesNotifier.openContent(
          backup.notes.singleWhere((n) => n.isLocked),
          dataKey,
        ),
        'PIN 4711\nšifra: žuta ćuprija',
      );
    }

    test('plain backup restores, planner included', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v3/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      await expectComplete(file.backup);
    });

    test('encrypted backup opens, planner included', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v3/backup-encrypted.json').readAsStringSync(),
      ) as EncryptedBackupFile;
      await expectComplete((await file.open(password))!);
    });
  });

  test('v3 backup with counters restores them', () {
    final file = BackupFile.parse(
      File('test/fixtures/v3/backup-with-counters.json').readAsStringSync(),
    ) as PlainBackupFile;
    expect(
      file.backup.counters.map((c) => (c.name, c.value)),
      [('Sklekovi (push-ups)', 42), ('Score', -3)],
    );
    expect(file.backup.plannerTasks, hasLength(2));
  });

  group('v3 planner / v4 backup (timed tasks)', () {
    void expectTimed(List<PlannerTask> tasks) {
      expect(
        tasks.map((t) => (t.title, t.day, t.start, t.end, t.done)),
        [
          ('Teretana (gym)', DateTime(2026, 10, 12), 480, 540, true),
          ('Late call', DateTime(2026, 10, 12), 1410, 1440, false),
        ],
      );
    }

    test('planner.json with times loads', () async {
      final dir = copyOf('test/fixtures/v3/storage');
      final storage = await AppStorage.open(directory: dir);
      expectTimed(storage.initialPlannerTasks);
      expect(
        dir.listSync().map((f) => f.uri.pathSegments.last),
        isNot(contains(contains('corrupt'))),
      );
    });

    test('v4 backup restores timed tasks', () {
      final file = BackupFile.parse(
        File('test/fixtures/v4/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectTimed(file.backup.plannerTasks);
      expect(file.backup.counters, hasLength(2));
    });

    test('tasks from before times have none (still shown, marked)', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v2/storage'),
      );
      expect(
        storage.initialPlannerTasks.every((t) => !t.hasTime),
        isTrue,
      );
    });
  });

  group('planner v4 / routines v1 / v5 backup (routines, colours)', () {
    void expectSample(List<PlannerTask> tasks, RoutineBook book) {
      expect(tasks.map((t) => '${t.title}:${t.color}'),
          ['Dentist:blue', 'Groceries:null']);
      expect(book.routines.map((r) => r.title), ['Gym', 'Read 📚']);
      final gym = book.routines.first;
      expect((gym.start, gym.end), (1080, 1140));
      expect(gym.weekdays, {1, 3, 5});
      expect((gym.from, gym.until, gym.color),
          (DateTime(2026, 10, 1), null, 'green'));
      expect(book.routines.last.until, DateTime(2026, 12, 31));
      final monday = DateTime(2026, 10, 12);
      expect(book.dayOf('r1', monday)!.skipped, isTrue);
      expect(book.dayOf('r2', monday)!.done, isTrue);
    }

    test('planner.json with colours and routines.json load', () async {
      final dir = copyOf('test/fixtures/v5/storage');
      final storage = await AppStorage.open(directory: dir);
      expectSample(storage.initialPlannerTasks, storage.initialRoutines);
      final names = dir.listSync().map((f) => f.uri.pathSegments.last);
      expect(names.where((n) => n.contains('corrupt')), isEmpty);
    });

    test('v5 backup restores tasks and routines', () {
      final file = BackupFile.parse(
        File('test/fixtures/v5/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.plannerTasks, file.backup.routines);
    });

    test('older backups and data have no routines', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v4/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.routines.isEmpty, isTrue);
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v3/storage'),
      );
      expect(storage.initialRoutines.isEmpty, isTrue);
    });
  });

  group('pins v1 / v6 backup (reminders)', () {
    void expectSample(List<PlannerPin> pins) {
      expect(
        pins.map((p) => '${p.title} ${p.day.day}/${p.day.month} ${p.time}'),
        ['Call mum 12/10 630', 'Take out the bins 🗑 13/10 1200'],
      );
    }

    test('pins.json loads', () async {
      final dir = copyOf('test/fixtures/v6/storage');
      final storage = await AppStorage.open(directory: dir);
      expectSample(storage.initialPins);
      final names = dir.listSync().map((f) => f.uri.pathSegments.last);
      expect(names.where((n) => n.contains('corrupt')), isEmpty);
    });

    test('v6 backup restores reminders with the tasks', () {
      final file = BackupFile.parse(
        File('test/fixtures/v6/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.plannerPins);
      expect(file.backup.plannerTasks.single.title, 'Work');
    });

    test('older backups and data have no reminders', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v5/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.plannerPins, isEmpty);
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v5/storage'),
      );
      expect(storage.initialPins, isEmpty);
    });
  });

  group('planner v5 / routines v2 / v7 backup (descriptions)', () {
    void expectSample(List<PlannerTask> tasks, RoutineBook book) {
      expect(
          tasks.map((t) => t.description), ['Bring the X-ray.\nFloor 2', null]);
      final pills = book.routines.single;
      expect((pills.title, pills.end - pills.start, pills.description),
          ('Pills 💊', 5, 'One with water'));
    }

    test('planner.json and routines.json with descriptions load', () async {
      final dir = copyOf('test/fixtures/v7/storage');
      final storage = await AppStorage.open(directory: dir);
      expectSample(storage.initialPlannerTasks, storage.initialRoutines);
      final names = dir.listSync().map((f) => f.uri.pathSegments.last);
      expect(names.where((n) => n.contains('corrupt')), isEmpty);
    });

    test('v7 backup restores descriptions', () {
      final file = BackupFile.parse(
        File('test/fixtures/v7/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.plannerTasks, file.backup.routines);
    });

    test('older data has no descriptions', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v5/storage'),
      );
      expect(storage.initialPlannerTasks.map((t) => t.description),
          everyElement(isNull));
    });
  });

  group('subscriptions.json v1 / v29 backup (subscriptions)', () {
    void expectSample(SubscriptionBook book) {
      expect(
        book.subscriptions.map((s) => (s.name, s.price, s.about, s.state)),
        [
          ('Claude', 20.0, false, SubscriptionState.active),
          ('Claude 2', 20.0, false, SubscriptionState.active),
          ('ChatGPT', 23.0, false, SubscriptionState.cancelled),
          ('Grok', 16.0, false, SubscriptionState.toCancel),
          ('AWS', 5.0, true, SubscriptionState.active),
          ('Spotify', 6.0, true, SubscriptionState.inactive),
        ],
      );
      final grok = book.byId('sub4')!;
      expect((grok.date, grok.card, grok.note, grok.remindBefore),
          (DateTime(2026, 11, 17), '', 'real ~30€', 2));
      expect(book.byId('sub6')!.date, isNull);
      expect(book.byId('sub1')!.card, 'Revolut 4421');
    }

    test('subscriptions.json version 1 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v29/storage'),
      );
      expectSample(storage.initialSubscriptions);
      expect(storage.unreadable, isEmpty);
    });

    test('v29 backup restores them', () {
      final file = BackupFile.parse(
        File('test/fixtures/v29/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.subscriptions);
      expect(file.backup.shopItems, hasLength(4), reason: "v28's too");
    });

    test('written as read', () {
      final json = jsonDecode(
          File('test/fixtures/v29/storage/subscriptions.json')
              .readAsStringSync()) as Map<String, dynamic>;
      final subs = json['subscriptions'] as List<dynamic>;
      expect([
        for (final e in subs)
          Subscription.fromJson(e as Map<String, dynamic>).toJson(),
      ], subs);
    });

    test('older backups have none', () {
      final file = BackupFile.parse(
        File('test/fixtures/v28/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.subscriptions.isEmpty, isTrue);
    });
  });

  group('packing.json v1 / v30 backup (packing lists)', () {
    void expectSample(PackingBook book) {
      expect(book.sections.map((s) => s.name), [
        'Documents',
        'Clothes',
        'Ski gear',
        'Toiletries',
        'Electronics',
        'Medicine',
        'Other',
      ]);
      expect(book.lists.map((l) => l.name), ['Jahorina ⛷', 'Beach']);
      final trip = book.byId('p1')!;
      expect(
        trip.items.map((i) => (i.name, i.sectionId, i.count, i.packed)),
        [
          ('Pasoš', 'documents', 1, true),
          ('Lična karta', 'documents', 1, false),
          ('Čarape', 'clothes', 5, false),
          ('Naočare', 'k1', 1, true),
          ('Punjač', 'electronics', 1, false),
          ('Kišobran', 'gone', 1, false),
        ],
      );
      // The shared sections became each list's own; its
      // section gone, it's shown under the last (Other, as before).
      expect(trip.sections, book.sections);
      expect(
        trip.grouped().map((g) => (g.$1.name, g.$2.length)),
        [
          ('Documents', 2),
          ('Clothes', 1),
          ('Ski gear', 1),
          ('Toiletries', 0),
          ('Electronics', 1),
          ('Medicine', 0),
          ('Other', 1)
        ],
      );
      expect(book.byId('p2')!.items.first.count, 2);
    }

    test('packing.json version 1 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v30/storage'),
      );
      expectSample(storage.initialPacking);
      expect(storage.unreadable, isEmpty);
    });

    test('v30 backup restores them', () {
      final file = BackupFile.parse(
        File('test/fixtures/v30/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.packing);
      expect(file.backup.subscriptions.subscriptions, hasLength(6),
          reason: "v29's too");
    });

    test('written as read (now with each list\'s sections)', () {
      final json = jsonDecode(
              File('test/fixtures/v30/storage/packing.json').readAsStringSync())
          as Map<String, dynamic>;
      final again = PackingBook.fromJson(json).toJson();
      expect(again['sections'], json['sections']);
      expect([
        for (final l in again['lists'] as List<dynamic>)
          {...l as Map<String, dynamic>}..remove('sections'),
      ], json['lists']);
    });

    test('older backups and phones: the usual sections, no lists', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v29/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.packing.lists, isEmpty);
      expect(file.backup.packing.sections, PackingBook.defaults);
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v29/storage'),
      );
      expect(storage.initialPacking.sections, PackingBook.defaults);
    });
  });

  group('packing.json v2 / v31 backup (each list its sections)', () {
    void expectSample(PackingBook book) {
      expect(book.sections.map((s) => s.name),
          ['Documents', 'Clothes', 'Toiletries', 'Other'],
          reason: 'the defaults');
      final trip = book.byId('p1')!;
      expect(trip.name, 'Jahorina ⛷');
      expect(trip.sections.map((s) => s.name),
          ['Dokumenta', 'Ski oprema', 'Odeća']);
      expect(
        trip
            .grouped()
            .map((g) => '${g.$1.name}: ${g.$2.map((i) => i.name).join(', ')}'),
        ['Dokumenta: Pasoš', 'Ski oprema: Naočare, Kaciga', 'Odeća: Čarape'],
      );
      expect(trip.items.map((i) => (i.count, i.packed)),
          [(1, true), (1, false), (1, true), (5, false)]);
      final beach = book.byId('p2')!;
      expect(beach.sections.map((s) => s.name), ['Beach stuff']);
      expect(beach.items, isEmpty, reason: 'an empty section kept');
    }

    test('packing.json version 2 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v31/storage'),
      );
      expectSample(storage.initialPacking);
      expect(storage.unreadable, isEmpty);
    });

    test('v31 backup restores them', () {
      final file = BackupFile.parse(
        File('test/fixtures/v31/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.packing);
      expect(file.backup.subscriptions.subscriptions, hasLength(6),
          reason: "v29's too");
    });

    test('written as read', () {
      final json = jsonDecode(
              File('test/fixtures/v31/storage/packing.json').readAsStringSync())
          as Map<String, dynamic>;
      expect(PackingBook.fromJson(json).toJson(),
          {'sections': json['sections'], 'lists': json['lists']});
    });
  });

  group('people.json v1 / v32 backup (People)', () {
    void expectSample(PeopleBook book, DateBook dates) {
      expect(book.people.map((p) => p.name), [
        'Marko Petrović',
        'Jelena Petrović',
        'Ana Petrović',
        'Luka Petrović',
        'Mila Jović',
        'Ivan Kovač',
        'Stefan Ilić',
      ]);
      final marko = book.byId('p1')!;
      expect(marko.highlighted, isTrue);
      expect(marko.birthday, const PersonDate(day: 12, month: 3, year: 1958));
      expect((marko.x, marko.y), (0.0, 0.0));
      final mila = book.byId('p5')!;
      expect((mila.deceased, mila.diedOn?.year), (true, 2015));
      expect(mila.ageAt(DateTime(2026, 10, 27)), 83, reason: 'at her death');
      expect(book.byId('p6')!.birthday, isNull);
      expect(book.byId('p3')!.note, 'Likes tulips');
      expect(book.byId('p3')!.dateId, 'd3');
      expect(book.relations.map((r) => r.id),
          ['r1', 'r2', 'r3', 'r4', 'r5', 'r6', 'r7'],
          reason: 'a kind from a newer app dropped');
      expect(book.parentsOf('p3'), ['p1', 'p2']);
      expect(book.relations.last.former, isTrue);
      expect(book.relations[5].label, 'Kum');
      expect((book.view.x, book.view.y, book.view.zoom), (80.0, 130.0, 0.75));
      final ana = dates.byId('d3')!;
      expect((ana.title, ana.personId), ('Ana Petrović', 'p3'));
      expect(dates.byId('d1')!.personId, isNull);
    }

    test('people.json version 1 loads, with its birthday in dates.json',
        () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v32/storage'),
      );
      expectSample(storage.initialPeople, storage.initialDates);
      expect(storage.unreadable, isEmpty);
    });

    test('v32 backup restores them', () {
      final file = BackupFile.parse(
        File('test/fixtures/v32/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.people!, file.backup.dates);
      expect(file.backup.packing.lists, hasLength(2), reason: "v31's too");
    });

    test('a backup from before them has none (and leaves them be)', () {
      final file = BackupFile.parse(
        File('test/fixtures/v31/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.people, isNull);
    });

    test('written as read (but the relation it drops)', () {
      final json = jsonDecode(
              File('test/fixtures/v32/storage/people.json').readAsStringSync())
          as Map<String, dynamic>;
      final again = PeopleBook.fromJson(json).toJson();
      expect(again['people'], json['people']);
      expect(again['relations'], (json['relations'] as List).take(7));
      expect(again['view'], json['view']);
    });
  });

  group('shop v4 / v28 backup (typed amounts)', () {
    void expectSample(List<ShopItem> items) {
      expect(
        items.map((i) => (i.name, i.quantity, i.count, i.text)),
        [
          ('Jaja 🥚', Quantity.text, 1, '1-2 kutije'),
          ('Peršun', Quantity.text, 3, 'a bunch'),
          ('Milk', Quantity.count, 2, '1 l'),
          ('Bread', null, 1, 'pola'),
        ],
      );
      expect(items.last.toBuy, isFalse);
    }

    test('shop.json version 4 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v28/storage'),
      );
      expectSample(storage.initialShopItems);
      expect(storage.unreadable, isEmpty);
    });

    test('v28 backup restores them', () {
      final file = BackupFile.parse(
        File('test/fixtures/v28/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.shopItems);
    });

    test('written as read (no text where none was)', () {
      for (final version in ['v8', 'v28']) {
        final json = jsonDecode(File('test/fixtures/$version/storage/shop.json')
            .readAsStringSync());
        final items = json['items'] as List<dynamic>;
        expect([
          for (final e in items)
            ShopItem.fromJson(e as Map<String, dynamic>).toJson(),
        ], items, reason: version);
      }
    });

    test('older shop items have no typed amount', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v8/storage'),
      );
      expect(storage.initialShopItems.map((i) => i.text), everyElement(''));
    });
  });

  group('shop v3 / v8 backup (quantities)', () {
    void expectSample(List<ShopItem> items) {
      expect(
        items.map((i) => (i.name, i.quantity, i.count, i.grams)),
        [
          ('Milk', Quantity.count, 2, 200.0),
          ('Flour', Quantity.weight, 1, 1500.0),
          ('Saffron 🌼', Quantity.weight, 4, 0.5),
          ('Bread', null, 3, 200.0),
        ],
      );
      expect(items.last.toBuy, isFalse);
    }

    test('shop.json with quantities loads', () async {
      final dir = copyOf('test/fixtures/v8/storage');
      final storage = await AppStorage.open(directory: dir);
      expectSample(storage.initialShopItems);
      final names = dir.listSync().map((f) => f.uri.pathSegments.last);
      expect(names.where((n) => n.contains('corrupt')), isEmpty);
    });

    test('v8 backup restores quantities', () {
      final file = BackupFile.parse(
        File('test/fixtures/v8/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.shopItems);
    });

    test('layout.json (Other\'s order, O9) loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v8/storage'),
      );
      expect(storage.initialLayout.hub.first, HubTool.counters);
      expect(storage.unreadable, isEmpty);
    });

    test('older shop items have none', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v2/storage'),
      );
      expect(storage.initialShopItems.map((i) => i.quantity),
          everyElement(isNull));
      expect(storage.initialShopItems.map((i) => (i.count, i.grams)),
          everyElement((1, 200.0)));
    });
  });

  group('placard v1 / v9 backup (Placard, O4)', () {
    test('placard.json loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v9/storage'),
      );
      expect((storage.initialPlacard.text, storage.initialPlacard.count),
          ('Why so quiet? 🤐', 41));
      expect(storage.unreadable, isEmpty);
    });

    test('v9 backup restores Placard', () {
      final file = BackupFile.parse(
        File('test/fixtures/v9/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect((file.backup.placard.text, file.backup.placard.count),
          ('Why so quiet? 🤐', 41));
      expect(file.backup.counters.single.value, 12);
    });

    test('older backups have a fresh one (the old Džoni count is ignored)', () {
      for (final path in [
        'test/fixtures/v4/backup-plain.json',
        'test/fixtures/v8/backup-plain.json',
      ]) {
        final file =
            BackupFile.parse(File(path).readAsStringSync()) as PlainBackupFile;
        expect(file.backup.placard.isSet, isFalse, reason: path);
      }
    });
  });

  group('counters v3 / v10 backup (counter options, O5)', () {
    void expectSample(List<Counter> counters) {
      expect(
        counters.map((c) => (c.name, c.value, c.step, c.color, c.min, c.max)),
        [
          ('Push-ups', 12, 1, null, null, null),
          ('Water 💧', 750, 250, 'blue', 0, 3000),
          ('Floor', -2, 1, null, -3, null),
        ],
      );
    }

    test('counters.json with options loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v10/storage'),
      );
      expectSample(storage.initialCounters);
      expect(storage.unreadable, isEmpty);
    });

    test('v10 backup restores counter options', () {
      final file = BackupFile.parse(
        File('test/fixtures/v10/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.counters);
    });

    test('older counters count by 1, with no limits', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v2/storage'),
      );
      expect(storage.initialCounters, isNotEmpty);
      expect(
        storage.initialCounters.map((c) => (c.step, c.color, c.min, c.max)),
        everyElement((1, null, null, null)),
      );
    });
  });

  group('medicine v1 / v11 backup (medicine tracker, O6)', () {
    void expectSample(MedicineBook book) {
      expect(book.medicines.map((m) => (m.name, m.dosesADay, m.until)), [
        ('Vitamin D 💊', 1, null),
        ('Antibiotic', 2, DateTime(2026, 10, 16)),
      ]);
      final day = DateTime(2026, 10, 11);
      expect(book.takenFor('m1', day, 0)!.at, DateTime(2026, 10, 11, 8, 4));
      expect(book.takenFor('m2', day, 1)!.at, DateTime(2026, 10, 11, 20, 31));
      expect(book.takenFor('m2', day, 0), isNull);
    }

    test('medicine.json loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v11/storage'),
      );
      expectSample(storage.initialMedicine);
      expect(storage.unreadable, isEmpty);
    });

    test('v11 backup restores the medicine tracker', () {
      final file = BackupFile.parse(
        File('test/fixtures/v11/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.medicine);
    });

    test('older backups have none', () {
      final file = BackupFile.parse(
        File('test/fixtures/v10/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.medicine.medicines, isEmpty);
    });
  });

  group('medicine v2 / v12 backup (dose states, O13)', () {
    void expectSample(MedicineBook book) {
      DoseTaken? mark(int month, int day) =>
          book.markFor('m1', DateTime(2026, month, day), 0);
      expect((mark(7, 1)!.state, mark(7, 1)!.at), (DoseState.taken, null),
          reason: 'filled in: no time');
      expect(mark(7, 2)!.state, DoseState.missed);
      expect(mark(7, 3)!.state, DoseState.unsure);
      expect(mark(10, 12)!.at, DateTime(2026, 10, 12, 7, 55));
      expect(book.takenCount('m1'), 2);
    }

    test('medicine.json version 2 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v12/storage'),
      );
      expectSample(storage.initialMedicine);
      expect(storage.unreadable, isEmpty);
    });

    test('v12 backup restores dose states', () {
      final file = BackupFile.parse(
        File('test/fixtures/v12/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.medicine);
    });

    test('version 1 doses read as taken, with their time', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v11/storage'),
      );
      final mark =
          storage.initialMedicine.markFor('m1', DateTime(2026, 10, 11), 0)!;
      expect((mark.state, mark.at),
          (DoseState.taken, DateTime(2026, 10, 11, 8, 4)));
    });
  });

  group('medicine v3 / v13 backup (remind again per medicine)', () {
    void expectSample(MedicineBook book) {
      final [iron, vitaminC] = book.medicines;
      expect((iron.name, iron.followUp), ('Iron 🩸', 240));
      expect(vitaminC.followUp, isNull);
      expect(book.markFor('m1', DateTime(2026, 10, 12), 0)!.at,
          DateTime(2026, 10, 12, 8, 2));
    }

    test('medicine.json version 3 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v13/storage'),
      );
      expectSample(storage.initialMedicine);
      expect(storage.unreadable, isEmpty);
    });

    test('v13 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v13/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.medicine);
    });

    test('version 2 medicines have none', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v12/storage'),
      );
      expect(storage.initialMedicine.medicines.single.followUp, isNull);
    });
  });

  group('medicine v4 / v14 backup (important medicines)', () {
    void expectSample(MedicineBook book) {
      final [heart, vitaminC] = book.medicines;
      expect((heart.name, heart.important), ('Heart pills ❤️', true));
      expect(vitaminC.important, isFalse);
      expect(book.markFor('m1', DateTime(2026, 10, 12), 0)!.at,
          DateTime(2026, 10, 12, 8, 1));
    }

    test('medicine.json version 4 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v14/storage'),
      );
      expectSample(storage.initialMedicine);
      expect(storage.unreadable, isEmpty);
    });

    test('v14 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v14/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.medicine);
    });

    test('version 3 medicines are not important', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v13/storage'),
      );
      expect(storage.initialMedicine.medicines.map((m) => m.important),
          everyElement(isFalse));
    });
  });

  group('todo.json v1 / v15 backup (the to-do note)', () {
    void expectSample(List<TodoItem> items) {
      expect(items.map((i) => (i.id, i.text)), [
        ('t1', 'Call the dentist 🦷'),
        ('t2', 'Pay the bills, šta god'),
        ('t3', 'Water the plants'),
      ]);
    }

    test('todo.json version 1 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v15/storage'),
      );
      expectSample(storage.initialTodo);
      expect(storage.unreadable, isEmpty);
    });

    test('v15 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v15/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.todo);
    });

    test('older backups and storage have none', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v14/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.todo, isEmpty);
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v14/storage'),
      );
      expect(storage.initialTodo, isEmpty);
    });
  });

  group('todo.json v2 / v16 backup (done to-dos)', () {
    void expectSample(List<TodoItem> items) {
      expect(items.map((i) => (i.text, i.done)), [
        ('Call the dentist 🦷', false),
        ('Pay the bills, šta god', true),
        ('Water the plants', false),
      ]);
    }

    test('todo.json version 2 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v16/storage'),
      );
      expectSample(storage.initialTodo);
      expect(storage.unreadable, isEmpty);
    });

    test('v16 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v16/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.todo);
    });

    test('version 1 things are not done', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v15/storage'),
      );
      expect(storage.initialTodo.map((i) => i.done), everyElement(isFalse));
    });
  });

  group('todo.json v3 / v21 backup (waiting to-dos)', () {
    void expectSample(List<TodoItem> items) {
      expect(items.map((i) => (i.text, i.done, i.waiting)), [
        ('Call the dentist 🦷', false, false),
        ('Pay the bills, šta god', true, false),
        ('Parcel from Ana 📦', false, true),
        ('Water the plants', false, false),
      ]);
    }

    test('todo.json version 3 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v21/storage'),
      );
      expectSample(storage.initialTodo);
      expect(storage.unreadable, isEmpty);
    });

    test('v21 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v21/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.todo);
    });

    test('older things are not waiting', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v16/storage'),
      );
      expect(storage.initialTodo.map((i) => i.waiting), everyElement(isFalse));
    });
  });

  group('food.json v1 / v22 backup (the food tracker, since removed)', () {
    test('its file is deleted, the rest loads as it was', () async {
      final dir = copyOf('test/fixtures/v22/storage');
      expect(File('${dir.path}/food.json').existsSync(), isTrue);
      final storage = await AppStorage.open(directory: dir);
      expect(File('${dir.path}/food.json').existsSync(), isFalse);
      expect(storage.unreadable, isEmpty);
    });

    test('a backup with it restores the rest; new backups have none', () {
      final file = BackupFile.parse(
        File('test/fixtures/v22/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.placard.text, 'Add text here!',
          reason: 'the rest read');
      expect(file.backup.toJson()['data'], isNot(contains('food')));
    });
  });

  group('dates.json v1 / v23 backup (birthdays & dates)', () {
    void expectSample(DateBook book) {
      expect(
          book.dates.map((d) => (
                d.id,
                d.title,
                d.type,
                d.day,
                d.month,
                d.year,
                d.yearly,
                d.note,
              )),
          [
            (
              'd1',
              'Ana 🎂',
              DateType.birthday,
              24,
              10,
              1995,
              true,
              'Knjiga, čokolada'
            ),
            ('d2', 'Mama i tata', DateType.anniversary, 29, 2, null, true, ''),
            ('d3', 'Ispit', DateType.event, 3, 11, 2026, false, 'Sala 4'),
          ]);
      expect(book.dates[0].reminders, const [
        DateReminder(daysBefore: 1, minutes: 540),
        DateReminder(daysBefore: 7, minutes: 1200),
      ]);
      expect(book.dates[1].reminders, isEmpty);
      expect(book.dates[2].reminders,
          const [DateReminder(daysBefore: 0, minutes: 420)]);
    }

    test('dates.json version 1 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v23/storage'),
      );
      expectSample(storage.initialDates);
      expect(storage.unreadable, isEmpty);
    });

    test('v23 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v23/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.dates);
    });

    test('older backups and storage have none', () async {
      final file = BackupFile.parse(
        File('test/fixtures/v22/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.dates.dates, isEmpty);
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v22/storage'),
      );
      expect(storage.initialDates.dates, isEmpty);
    });

    test('a date from version 1 lasts a day', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v23/storage'),
      );
      expect(storage.initialDates.dates.map((d) => d.days), [1, 1, 1]);
    });
  });

  group('dates.json v2 / v24 backup (lasting days)', () {
    void expectSample(DateBook book) {
      expect(
          book.dates.map((d) => (
                d.id,
                d.title,
                d.type,
                d.day,
                d.month,
                d.year,
                d.yearly,
                d.days,
                d.span,
                d.note
              )),
          [
            (
              'd1',
              'Ljetovanje 🏖',
              DateType.holiday,
              1,
              8,
              null,
              true,
              10,
              10,
              'Ponesi kremu'
            ),
            (
              'd2',
              'Sajam',
              DateType.event,
              30,
              12,
              2026,
              false,
              4,
              4,
              'Hala 1'
            ),
            ('d3', 'Ana 🎂', DateType.birthday, 24, 10, 1995, true, 1, 1, ''),
          ]);
      expect(book.dates[0].reminders,
          const [DateReminder(daysBefore: 7, minutes: 1080)]);
      expect(book.dates[1].reminders, isEmpty);
      expect(book.dates[2].reminders, const [DateReminder.standard]);
      // Into the new year.
      expect(book.on(DateTime(2027, 1, 2)).single.id, 'd2');
      expect(book.on(DateTime(2027, 1, 3)), isEmpty);
    }

    test('dates.json version 2 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v24/storage'),
      );
      expectSample(storage.initialDates);
      expect(storage.unreadable, isEmpty);
    });

    test('v24 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v24/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.dates.dates, hasLength(3));
      expectSample(file.backup.dates);
    });
  });

  group('dates.json v3 / v25 backup (kinds)', () {
    void expectSample(DateBook book) {
      expect(
          book.dates.map((d) => (
                d.id,
                d.title,
                d.type,
                d.kind,
                d.kindNow,
                d.year,
                d.yearly,
                d.days,
                d.note
              )),
          [
            (
              'd1',
              'Jahorina ⛷',
              DateType.holiday,
              DateKind.skiing,
              DateKind.skiing,
              2027,
              false,
              5,
              'Ski pass'
            ),
            (
              'd2',
              'Venčanje Ane i Marka',
              DateType.event,
              DateKind.wedding,
              DateKind.wedding,
              2027,
              false,
              1,
              ''
            ),
            ('d3', 'Ana 🎂', DateType.birthday, null, null, 1995, true, 1, ''),
          ]);
      expect(book.dates[1].reminders, DateReminder.weddingDefaults);
      expect(book.dates[2].reminders, DateReminder.defaults);
    }

    test('dates.json version 3 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v25/storage'),
      );
      expectSample(storage.initialDates);
      expect(storage.unreadable, isEmpty);
    });

    test('v25 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v25/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.dates);
    });

    test('older dates have no kind', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v24/storage'),
      );
      expect(storage.initialDates.dates.map((d) => d.kind), [null, null, null]);
    });
  });

  group('dates.json v4 / v27 backup (ski travel)', () {
    void expectSample(DateBook book) {
      final ski = book.dates.first;
      expect(ski.title, 'Jahorina ⛷');
      expect(ski.kindNow, DateKind.skiing);
      expect(ski.travelHours, 5);
      expect(ski.leaveAt, 7 * 60);
      expect(ski.backAt, 10 * 60);
      expect(ski.hasTravel, isTrue);
      expect(book.dates[1].travelHours, 0);
      expect(book.dates[1].leaveAt, DateEntry.leaveDefault);
    }

    test('dates.json version 4 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v27/storage'),
      );
      expectSample(storage.initialDates);
      expect(storage.unreadable, isEmpty);
    });

    test('v27 backup restores it', () {
      final file = BackupFile.parse(
        File('test/fixtures/v27/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.dates);
    });

    test('older ski holidays have no travel', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v25/storage'),
      );
      expect(storage.initialDates.dates.first.hasTravel, isFalse);
    });
  });

  test('notifications.json version 1 loads', () async {
    final storage = await AppStorage.open(
      directory: copyOf('test/fixtures/v16/storage'),
    );
    final log = storage.initialNotificationLog;
    expect(log.scheduled.map((n) => (n.title, n.kind, n.target)), [
      ('Iron 🩸', 'medicine', 'medicine'),
      ('Zubar, čet', 'planner', 'planner|2026-10-13|660'),
    ]);
    expect(log.scheduled.last.at.toUtc(), DateTime.utc(2026, 10, 13, 8, 50));
    expect(log.scheduled.last.body, 'In 10 min · 11:00–12:00');
    expect(log.clearedAt!.toUtc(), DateTime.utc(2026, 10, 12, 19));
    expect(storage.unreadable, isEmpty);
  });

  group('pip.json v1 / v17 backup (Pip, the pet)', () {
    void expectSample(PipLife? pip) {
      expect(pip!.name, 'Bip 2');
      expect(pip.born!.toUtc(), DateTime.utc(2026, 10, 13, 20, 30));
      expect(pip.hatched, isTrue);
    }

    test('pip.json version 1 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v17/storage'),
      );
      expectSample(storage.initialPip);
      // From before his energy: full, no batteries yet.
      expect(storage.initialPip.energy, PipLife.fullEnergy);
      expect(storage.initialPip.energyAt, isNull);
      expect(storage.initialPip.batteries, 0);
      expect(storage.unreadable, isEmpty);
    });

    test('v17 backup restores him', () {
      final file = BackupFile.parse(
        File('test/fixtures/v17/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.pip);
    });

    test('before him: an egg; older backups leave him be', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v16/storage'),
      );
      expect(storage.initialPip, PipLife.egg);
      final file = BackupFile.parse(
        File('test/fixtures/v16/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.pip, isNull);
    });
  });

  group('pip.json v2 / v18 backup (his energy)', () {
    void expectSample(PipLife? pip) {
      expect(pip!.name, 'Bip 3');
      expect(pip.born!.toUtc(), DateTime.utc(2026, 10, 13, 20, 30));
      expect(pip.energy, 1.5);
      expect(pip.energyAt!.toUtc(), DateTime.utc(2026, 10, 14, 6));
      expect(pip.batteries, 2);
      expect(pip.nextBatteryAt!.toUtc(), DateTime.utc(2026, 10, 14, 9, 15));
      expect(pip.offSeen, isFalse);
      expect(pip.sleepSeen, '2026-10-13');
      expect(pip.wakeSeen, isNull);
    }

    test('pip.json version 2 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v18/storage'),
      );
      expectSample(storage.initialPip);
      expect(storage.unreadable, isEmpty);
    });

    test('v18 backup restores him where he was', () {
      final file = BackupFile.parse(
        File('test/fixtures/v18/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.pip);
    });
  });

  group('pip.json v3 / v26 backup (his adventures)', () {
    void expectSample(PipLife? pip) {
      expect(pip!.name, 'Bip 4');
      expect(pip.energy, 2.5);
      expect(pip.adventurer, isTrue);
      expect(pip.registeredAt!.toUtc(), DateTime.utc(2026, 10, 17, 11, 30));
      expect(pip.minutesOut, 390);
      expect(pip.outDay, '2026-10-18');
      expect(pip.outFrom!.toUtc(), DateTime.utc(2026, 10, 18, 10));
      expect(pip.breakAt!.toUtc(), DateTime.utc(2026, 10, 18, 12, 10));
    }

    test('pip.json version 3 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v26/storage'),
      );
      expectSample(storage.initialPip);
      expect(storage.unreadable, isEmpty);
    });

    test('v26 backup restores him, out where he was', () {
      final file = BackupFile.parse(
        File('test/fixtures/v26/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.pip);
    });

    test('older Pips aren\'t adventurers', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v18/storage'),
      );
      expect(storage.initialPip.adventurer, isFalse);
      expect(storage.initialPip.minutesOut, 0);
    });
  });

  group('people.json v2 / v36 backup (years alone, no name)', () {
    void expectSample(PeopleBook book) {
      final [stevan, unnamed, marko] = book.people;
      expect(stevan.birthday, const PersonDate.yearOnly(1931));
      expect(stevan.diedOn, const PersonDate.yearOnly(2015));
      expect((unnamed.name, unnamed.shownName), ('', 'Unnamed'));
      expect(unnamed.diedOn, const PersonDate(day: 4, month: 2, year: 1988));
      expect(marko.birthday, const PersonDate(day: 12, month: 3, year: 1958));
      expect(book.relations, hasLength(2));
    }

    test('people.json version 2 loads, and is written the same', () async {
      final dir = copyOf('test/fixtures/v36/storage');
      final storage = await AppStorage.open(directory: dir);
      expectSample(storage.initialPeople);
      expect(storage.unreadable, isEmpty);
      await storage.savePeople(storage.initialPeople);
      await storage.flush();
      expect(
          jsonDecode(File('${dir.path}/people.json').readAsStringSync()),
          jsonDecode(File('test/fixtures/v36/storage/people.json')
              .readAsStringSync()));
    });

    test('v36 backup restores them', () {
      final file = BackupFile.read(
              File('test/fixtures/v36/backup-plain.zip').readAsBytesSync())
          as PlainBackupFile;
      expectSample(file.backup.people!);
      expect(file.backup.heart, isNotNull, reason: "v35's too");
    });
  });

  group('heart.json v1 / v35 backup (blood pressure and pulse)', () {
    void expectSample(HeartBook book) {
      expect(
        [
          for (final r in book.readings)
            (r.id, r.at, r.upper, r.lower, r.pulse, r.palpitations)
        ],
        [
          ('h4', DateTime(2026, 12, 24), 185, 121, null, false),
          ('h3', DateTime(2026, 12, 23, 13), null, null, 48, false),
          ('h2', DateTime(2026, 12, 22, 21, 30), 142, 88, 96, true),
          ('h1', DateTime(2026, 12, 22, 8, 10), 118, 76, 64, false),
        ],
      );
      expect(book.byId('h2')!.note, 'Posle kafe ☕, šta god');
    }

    test('loads, and is written as read', () async {
      final dir = copyOf('test/fixtures/v35/storage');
      final storage = await AppStorage.open(directory: dir);
      expect(storage.unreadable, isEmpty);
      expectSample(storage.initialHeart);
      await storage.saveHeart(storage.initialHeart);
      await storage.flush();
      expect(File('${dir.path}/heart.json').readAsStringSync(),
          File('test/fixtures/v35/storage/heart.json').readAsStringSync());
    });

    test('v35 backup restores them', () {
      final file = BackupFile.read(
              File('test/fixtures/v35/backup-plain.zip').readAsBytesSync())
          as PlainBackupFile;
      expectSample(file.backup.heart!);
      expect(file.backup.notes.single.title, 'Groceries');
    });

    test('a backup from before them has none (and leaves the page be)', () {
      final file = BackupFile.read(
              File('test/fixtures/v34/backup-plain.zip').readAsBytesSync())
          as PlainBackupFile;
      expect(file.backup.heart, isNull);
    });
  });

  group('documents.json v1 / v34 backup (Documents, a zip)', () {
    void expectSample(DocumentBook book) {
      expect(book.items.map((d) => d.name),
          ['Pasoš 🛂', 'Veš mašina', 'Library card']);
      final passport = book.items[0];
      expect(passport.kind, DocKind.document);
      expect(passport.expires, DateTime(2031, 3, 3));
      expect(passport.remind, DocRemind.sixMonths);
      expect(passport.pictures[1].turns, 1);
      final receipt = book.items[1];
      expect((receipt.shop, receipt.price, receipt.warranty),
          ('Tehnika', '449 €', true));
      expect(receipt.warrantyTo, DateTime(2028, 11, 23));
      expect(book.items[2].barcode, '1764000000000004-0');
      expect(book.fileIds, hasLength(5));
    }

    Future<void> expectPictures(Map<String, List<int>> pictures) async {
      for (var i = 0; i < 5; i++) {
        expect(pictures['176400000000000$i-0']?.length, 47 + i);
        expect(pictures['176400000000000$i-0']?[4], i);
      }
    }

    test('loads, with its pictures', () async {
      final dir = copyOf('test/fixtures/v34/storage');
      final pictures = Directory('${dir.path}/documents')..createSync();
      for (final f in Directory('test/fixtures/v34/storage/documents')
          .listSync()
          .whereType<File>()) {
        f.copySync('${pictures.path}/${f.uri.pathSegments.last}');
      }
      final storage = await AppStorage.open(directory: dir);
      expect(storage.unreadable, isEmpty);
      expectSample(DocumentBook.fromJson(storage.initialDocuments!));
      await expectPictures({
        for (final id in await storage.documentFiles.ids())
          id: (await storage.documentFiles.read(id))!,
      });
    });

    test('v34 backup (a zip) restores them and their pictures', () async {
      final file = BackupFile.read(
              File('test/fixtures/v34/backup-plain.zip').readAsBytesSync())
          as PlainBackupFile;
      expectSample(file.backup.documents!);
      await expectPictures(file.backup.pictures);
      expect(file.backup.notes.single.title, 'Groceries');
    });

    test('v34 encrypted backup opens with its password', () async {
      final file = BackupFile.read(
              File('test/fixtures/v34/backup-encrypted.zip').readAsBytesSync())
          as EncryptedBackupFile;
      expect(await file.open('wrong password'), isNull);
      final backup = (await file.open('fixture password'))!;
      expectSample(backup.documents!);
      await expectPictures(backup.pictures);
    });

    test('older backups, read as bytes, still restore (no Documents)', () {
      for (final v in [1, 2, 3, 20, 33]) {
        final file = BackupFile.read(
            File('test/fixtures/v$v/backup-plain.json').readAsBytesSync());
        expect(file, isA<PlainBackupFile>(), reason: 'v$v');
        expect((file as PlainBackupFile).backup.documents, isNull);
      }
      final encrypted = BackupFile.read(
          File('test/fixtures/v2/backup-encrypted.json').readAsBytesSync());
      expect(encrypted, isA<EncryptedBackupFile>());
    });
  });

  group('pip.json v4 / v33 backup (his quests)', () {
    void expectSample(PipLife? pip) {
      expect(pip!.name, 'Bip 5');
      expect(pip.minutesOut, 4200);
      expect(pip.questId, 'house');
      expect(pip.questFrom!.toUtc(), DateTime.utc(2026, 11, 1, 9, 5));
      expect(pip.questMinutes, 245);
      expect(pip.questCountedTo!.toUtc(), DateTime.utc(2026, 11, 2, 9, 30));
      expect(pip.questsDone.single.id, 'well');
      expect(
          pip.questsDone.single.at.toUtc(), DateTime.utc(2026, 10, 30, 19, 10));
    }

    test('pip.json version 4 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v33/storage'),
      );
      expectSample(storage.initialPip);
      expect(storage.unreadable, isEmpty);
    });

    test('v33 backup restores his quest where it was', () {
      final file = BackupFile.parse(
        File('test/fixtures/v33/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.pip);
    });

    test('written back as read', () {
      final json = jsonDecode(
              File('test/fixtures/v33/storage/pip.json').readAsStringSync())
          as Map<String, dynamic>;
      final again = PipLife.fromJson(json).toJson();
      expect(again['quest'], json['quest']);
      expect(again['questsDone'], json['questsDone']);
    });

    test('older Pips have no quests', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v26/storage'),
      );
      expect(storage.initialPip.questId, isNull);
      expect(storage.initialPip.questMinutes, 0);
      expect(storage.initialPip.questsDone, isEmpty);
    });
  });

  group('medicine.json v5 / v19 backup (weekdays)', () {
    void expectSample(MedicineBook book) {
      final vitamin = book.medicines.firstWhere((m) => m.id == 'm1');
      expect(vitamin.name, 'Vitamin D 💊');
      expect(vitamin.weekdays, {1, 3, 5});
      expect(vitamin.isOn(DateTime(2026, 10, 12)), isTrue, reason: 'Monday');
      expect(vitamin.isOn(DateTime(2026, 10, 13)), isFalse, reason: 'Tuesday');
      final iron = book.medicines.firstWhere((m) => m.id == 'm2');
      expect(iron.weekdays, isNull, reason: 'every day');
      expect(book.taken.single.medicine, 'm1');
    }

    test('medicine.json version 5 loads', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v19/storage'),
      );
      expectSample(storage.initialMedicine);
      expect(storage.unreadable, isEmpty);
    });

    test('v19 backup restores them', () {
      final file = BackupFile.parse(
        File('test/fixtures/v19/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.medicine);
    });
  });

  group('recipes.json, ingredients.json v1 / v20 backup', () {
    void expectSample(List<Recipe> recipes, IngredientBook ingredients) {
      expect(recipes.map((r) => r.id), ['r1', 'r2'], reason: 'in order');
      final pancakes = recipes.first;
      expect(pancakes.name, 'Palačinke 🥞');
      expect(pancakes.prepMinutes, 25);
      expect(pancakes.type, RecipeType.breakfast);
      expect(
        [
          for (final i in pancakes.ingredients)
            (i.ingredientId, i.name, i.quantity)
        ],
        [
          ('i1', 'Flour', '200 g'),
          ('i3', 'Milk', '300 ml'),
          ('i4', 'Eggs 🥚', '2'),
          (null, 'Salt', 'a pinch'),
        ],
      );
      expect(pancakes.method, startsWith('## Steps'));
      expect(pancakes.createdAt.toUtc(), DateTime.utc(2026, 10, 14, 9));
      expect(pancakes.modifiedAt.toUtc(), DateTime.utc(2026, 10, 14, 9, 30));
      final tea = recipes.last;
      expect(tea.prepMinutes, isNull);
      expect(tea.type, isNull);
      expect(tea.ingredients, isEmpty);
      expect(ingredients.sections.map((s) => s.name), ['Baking', 'Dairy']);
      expect(ingredients.all.map((i) => i.name),
          ['Flour', 'Sugar', 'Milk', 'Eggs 🥚']);
    }

    test('recipes.json and ingredients.json version 1 load', () async {
      final storage = await AppStorage.open(
        directory: copyOf('test/fixtures/v20/storage'),
      );
      expectSample(storage.initialRecipes, storage.initialIngredients);
      expect(storage.unreadable, isEmpty);
    });

    test('v20 backup restores them', () {
      final file = BackupFile.parse(
        File('test/fixtures/v20/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expectSample(file.backup.recipes, file.backup.ingredients);
    });

    test('a backup from before them has none', () {
      final file = BackupFile.parse(
        File('test/fixtures/v19/backup-plain.json').readAsStringSync(),
      ) as PlainBackupFile;
      expect(file.backup.recipes, isEmpty);
      expect(file.backup.ingredients.sections, isEmpty);
    });
  });

  test('settings.json with page locks (O7) loads them', () async {
    final storage = await AppStorage.open(
      directory: copyOf('test/fixtures/v13/storage'),
    );
    expect(storage.initialSectionLocks, {AppSection.shop});
    expect(storage.initialPageLocks, {HubTool.placard, HubTool.medicine});
  });

  test('settings.json with the to-do lock loads it', () async {
    final storage = await AppStorage.open(
      directory: copyOf('test/fixtures/v21/storage'),
    );
    expect(storage.initialTodoLocked, isTrue);
    final older = await AppStorage.open(
      directory: copyOf('test/fixtures/v13/storage'),
    );
    expect(older.initialTodoLocked, isFalse);
    expect(older.initialPageLocks, {HubTool.placard, HubTool.medicine},
        reason: 'the others as they were');
  });

  test('backups from before the planner restore with no tasks', () {
    for (final path in [
      'test/fixtures/v1/backup-plain.json',
      'test/fixtures/v2/backup-plain.json',
    ]) {
      final file =
          BackupFile.parse(File(path).readAsStringSync()) as PlainBackupFile;
      expect(file.backup.plannerTasks, isEmpty, reason: path);
      expect(file.backup.counters, isEmpty, reason: path);
    }
  });

  test('a file from a newer format is kept aside, not misread', () async {
    final dir = Directory.systemTemp.createTempSync('compat_newer');
    addTearDown(() => dir.deleteSync(recursive: true));
    final newer =
        jsonEncode({'version': AppStorage.formatVersion + 1, 'notes': []});
    File('${dir.path}/notes.json').writeAsStringSync(newer);

    final storage = await AppStorage.open(directory: dir);

    expect(storage.initialNotes, isEmpty);
    final kept = dir
        .listSync()
        .whereType<File>()
        .singleWhere((f) => f.path.contains('notes.json.corrupt-'));
    expect(kept.readAsStringSync(), newer, reason: 'kept intact');
  });

  test('the fixtures are the frozen originals', () async {
    // Guards against "fixing" a fixture instead of the code: these are the
    // SHA-256 hashes of the files as first written.
    const expected = {
      'test/fixtures/v1/backup-encrypted.json':
          '2869f75b7b564146048f266de1ee33a77f30d71f97faba4e4a4abe3a5076aeb4',
      'test/fixtures/v1/backup-plain.json':
          'fa73019263647212a988a8a4f9c9aa00bd49f923e1b7248adf1cf6fff43b49f8',
      'test/fixtures/v1/storage/notes.json':
          '275102f2b322a18baca21c6a44f3ebc4332c01be0b3da0ce6ed4d8481f5e5f6e',
      'test/fixtures/v1/storage/security.json':
          '60a13aad885197272595c40c3ff4b9dec427abe0db9c9c47ba6fa9467c9522de',
      'test/fixtures/v1/storage/shop.json':
          '7188622d7ea03d5c34f3215938067caf037f3085d17d252c173585420e4b0c6b',
      'test/fixtures/v2/backup-encrypted.json':
          '3506088d05c89d7a56ad408e4cd0b0e063ec5929c26841cb76633bef8f83a39c',
      'test/fixtures/v2/backup-plain.json':
          'dd8e5281208d99ba28c63a85f6f32d28af3441c94e7ceb577c673005e35c349f',
      'test/fixtures/v3/storage/planner.json':
          '2a2c5aaa83ce538d08e4d969612f95d6d5d3acd49687e00b09559d3047f75a0d',
      'test/fixtures/v4/backup-plain.json':
          '20376e060b09d9df4f0fcf1758f3af32095be6603dd040abc10a0c111c6e8425',
      'test/fixtures/v2/storage/counters.json':
          'aa7cc75ffd4476327da6f0b82a1f6b06e580777033d159ab45311ad989d09a47',
      'test/fixtures/v3/backup-with-counters.json':
          '3caa3fc9fe9a61f7055ee2091c9c658eeb75e392aaaa3e6bca6226318b3428ff',
      'test/fixtures/v2/storage/planner.json':
          'a3928ad12d0fe19977f0f049343a1584ec4b954f67dbb946d9eaa19ac608a57e',
      'test/fixtures/v3/backup-encrypted.json':
          'af41612a6763d3e61c017c4de4c13ec405847c85d2d3541e38e08fb83015a6e7',
      'test/fixtures/v3/backup-plain.json':
          'd3ce39c714e6e9751105d91fa676d54d7a2473a84abe2e7ec0403e08ea411f01',
      'test/fixtures/v2/storage/notes.json':
          '551f9ec617ceb9cf43e39e113c49bc993347433187abb956733f52655c92d535',
      'test/fixtures/v2/storage/security.json':
          '977d67f7aad3bb708b27b54f969c4af5a49323950ae93af0ff9d14a29d4f467b',
      'test/fixtures/v2/storage/shop.json':
          '759bf01a1403bed48cdbcdd8324f10eea13bfd96c0ceebe5dea7e5e34a078271',
      'test/fixtures/v5/storage/planner.json':
          '032c424c3e1e80d13e47caa00edf6f794a3bdbfa11dbad352f42ce417d79ed6b',
      'test/fixtures/v5/storage/routines.json':
          '9d4ea183f1974569b55854aec71011324efd98f3d0c154fcf31450de647b99cc',
      'test/fixtures/v5/backup-plain.json':
          '334cd0ea01e4a29a0c53eb7fd2c1f32944a085ff3f51c0156da2b2f4eb3c2d2b',
      'test/fixtures/v6/storage/pins.json':
          'a4462a5a94d563eccfb85a17d059949d61b8c94343ae37eb804d42f381c0258f',
      'test/fixtures/v6/backup-plain.json':
          'fb141bdd6b34ef8791a9ed76d42cd85335f95fe37a94a900716af07d8a569627',
      'test/fixtures/v7/storage/planner.json':
          'c8f94175dc1691f1f6481559b8ecadd8afb5dc830951cede751b37309ddf15de',
      'test/fixtures/v7/storage/routines.json':
          '369f0338c403827369a6ab1d18eb2c023d0cebb3cbe73a2be4aa435e64ef4d4e',
      'test/fixtures/v7/backup-plain.json':
          '41628bbf3f82d529236ff34fa2886191bb92a3ac8902334a15c92586c4889052',
      'test/fixtures/v8/storage/shop.json':
          '833cc85385498b4ee601e343f9b7a04aefec2a30c6e3d680997ee86f6754d2a4',
      'test/fixtures/v8/backup-plain.json':
          '70a4f3dc35e9ef3a315b3a6c7d195b6aa3eb1183e51db186f765b3c420860742',
      'test/fixtures/v9/storage/placard.json':
          '110be31666a8ed658f5f7a38a3a6229b263dfd2f80f5f6c38d001ce2740b7e0b',
      'test/fixtures/v9/backup-plain.json':
          'bbd720bb1a8a58ab221289e9a894019a3f52e20282a078907a752f83bdf7432f',
      'test/fixtures/v10/storage/counters.json':
          '781da94fbe27d818356cd2f787e0ab094c2e6098565261b24d74eb7e559551dd',
      'test/fixtures/v10/backup-plain.json':
          '97bd4e11044a5f26bff2521c246ac49b87da5ec1f76d5e7514bb7116f12f873d',
      'test/fixtures/v11/storage/medicine.json':
          'f0a34c25e1e843a90eca8b6f3b3573413d4850552471a44e27b55f17d6d40ce2',
      'test/fixtures/v11/backup-plain.json':
          '957ea75a7409465f13e48a2a20db9929fb8c05b72eceb6c838904e66db9ff4a9',
      'test/fixtures/v12/storage/medicine.json':
          '82811a307c040ee98ae347c8793c3aa2cf1656a5e7201abea59f5119d87b2c30',
      'test/fixtures/v12/backup-plain.json':
          '2ba01bb04b33e1a5c16a76224d7339a44e5c9f8b5f8124716de10c7d9ef52e75',
      'test/fixtures/v13/storage/medicine.json':
          '42e2e740aa34861e8564a1eb1552ffcc4ab18fe2f826fdf9ce8e5d10257dbe5a',
      'test/fixtures/v13/backup-plain.json':
          '56b1a7cd9dc07d1e48fa76fc906ea9b94c3f0a8332acb3b35e2fb6c40d25174e',
      'test/fixtures/v14/storage/medicine.json':
          '363069098653b44771ddd73f008f6522b53b5663ac21065869fe85416e5b1e8c',
      'test/fixtures/v14/backup-plain.json':
          '8ab0ceded332cfb23f5dc0694161259b46527fd943c5748127099bb7e37b8dac',
      'test/fixtures/v15/storage/todo.json':
          '08cbf1c49b60b341d5c9c55756a77f63340a649b1e8b89222dc5876d96953a7b',
      'test/fixtures/v15/backup-plain.json':
          '7b152eb6450c34821620cf5fc0518aba22231334aa423f298e734a65c6720965',
      'test/fixtures/v16/storage/todo.json':
          '49ac46bdc944294b55e21d4edec324a21e06441a74eba602a21084431219f873',
      'test/fixtures/v16/backup-plain.json':
          '7fe387a63e7fe6fcfec32b8529001e29e1bfece45683b49be9b3bd19b7d97bef',
      'test/fixtures/v16/storage/notifications.json':
          '1157e0d44eaaa195391bd23e526b6ee8df8372925bbbf127e8a7228063fbe565',
      'test/fixtures/v17/storage/pip.json':
          '42af9cbe1b6e4f6787bf7b551c2662e736698733ea8e4855a8479791bffc8524',
      'test/fixtures/v17/backup-plain.json':
          'b9bfd92486de0d507b725942431714bdd522a299bfa978514abb2106a44e79bf',
      'test/fixtures/v18/storage/pip.json':
          'ec85365016f06a8775e094b0e23246af8c2530a2abd7d4e1a28be700310adc64',
      'test/fixtures/v18/backup-plain.json':
          '1d4a2ab1f41db00e5c7f055bc671601bbaec66596f86b89615373c6bf935a82a',
      'test/fixtures/v19/storage/medicine.json':
          '3bbcb12712361c465d53a41034f2b4eb4c833b071b8e72087c1553902d89a4f1',
      'test/fixtures/v19/backup-plain.json':
          '8d4b96358cc4c6592a216cf14f69ac5e557c7692d29caed56d9a5119fe0a9835',
      'test/fixtures/v20/storage/recipes.json':
          '82f5947b18f812b7c04b3afc38586615afdb0b918374a8d51eddfec6fc6971d5',
      'test/fixtures/v20/storage/ingredients.json':
          '08c1962f89598343a67a8a3033da564b1ecc062a8675062d0e7bff8b5a3da0ec',
      'test/fixtures/v20/backup-plain.json':
          '152bb759732f5e3e7536b54c4faf1e043e2cadba7066b5a348d77d42039bd991',
      'test/fixtures/v21/storage/todo.json':
          '44ca98b389c273ed0f0ae695161844a5d087c08dfc415fba243919adcdb1be7b',
      'test/fixtures/v21/storage/settings.json':
          'b49d8b8d8fae3bd37633f7e47e446b56b6792be80d6e0251feb3a2e3dc524c97',
      'test/fixtures/v21/backup-plain.json':
          '008ed9a7d9292d768ef92a16a6bb8f79abbd3a180203685bc6a0975647a76736',
      'test/fixtures/v22/storage/food.json':
          '3f63df4096c910d142d4531435cf055d6cf9031fbca4708b0df5082b3bafd753',
      'test/fixtures/v22/backup-plain.json':
          '4791669538d2706799a1203342118f1ff4cc4e4f27a17236237d8c3ff840308d',
      'test/fixtures/v23/storage/dates.json':
          '263b76a17f5dd3f9d24a9f8bc4c2d6ece5954983034f39ffc56a48385e2dc057',
      'test/fixtures/v23/backup-plain.json':
          'b7fe1f4ea2a469b4bb1950691900d53afa7eb581af11f13ddae3f6cc66c561ce',
      'test/fixtures/v24/storage/dates.json':
          '6038dd679d774288fdc6ff82d66282c3394bdd23ab734c5b04e63686560a1a76',
      'test/fixtures/v24/backup-plain.json':
          '0176927ff8cb861b80f27cc94b7e1cb6f520a10ab6aee2f049b88704198d91ea',
      'test/fixtures/v25/storage/dates.json':
          'bce63f7175c4c910ce679ee54f8850d33ea6a02edbe24e4fc4c4f01fadd88027',
      'test/fixtures/v25/backup-plain.json':
          '8ca336780769eb072937a3932302f794598d8d77b8a3651f4150a450bba084da',
      'test/fixtures/v26/storage/pip.json':
          '285adbfa6ba47b66a9377730db5374679e41e75c2e4dd3374e12bd14ea3258a0',
      'test/fixtures/v26/backup-plain.json':
          '8c52d2d96e13a29b6879ecb15c89b8cf9e0cd352d1ddbaa1eba16c7cb6c1d7fa',
      'test/fixtures/v27/storage/dates.json':
          '295073184b7b5ea52bcc6820d4839ce81910a0937032f22443f8b7b1490eda14',
      'test/fixtures/v27/backup-plain.json':
          '0744095d21a1f853bf48d572002bc9d8b668794e58674bc363f5f260f8348188',
      'test/fixtures/v28/storage/shop.json':
          'b6ce8ce3e2fcd44584170708142bce02ebc1a3f850497a3081b69ec89210a900',
      'test/fixtures/v28/backup-plain.json':
          '7f9bebf2576942a8b732d5c6ac3455a7d5c990c588543b135f76d05e2b6ce904',
      'test/fixtures/v29/storage/subscriptions.json':
          '36bd429d24107300b213915f6a335c69a9cd2d5910c778e9da285bee9768d159',
      'test/fixtures/v29/backup-plain.json':
          '30b51e18d1417ec1821bdbad8e7f6f20fab5295b7737f4e769e95757a82d0982',
      'test/fixtures/v30/storage/packing.json':
          'c43964e11e0e15344ae7efc8a3843bb10bb036c5a372ebe48c5fc80bf1095b70',
      'test/fixtures/v30/backup-plain.json':
          'd92d548956785c285c4988c5ae732f4cb86df202938c2d227df3cd02c4146230',
      'test/fixtures/v31/storage/packing.json':
          '5e70786fd57462721c9fb51b4cbfd1e736f84430dd5a70eb42144c71ff011344',
      'test/fixtures/v31/backup-plain.json':
          'c6bbfdff61670c7be366669847fbf381332ad0a88a1f925aa27ddc2da6316dbe',
      'test/fixtures/v32/storage/people.json':
          'ace1bea3f220124b7bfd356a6f33c54d7463fd50c512ccfc9e5e430aef05cd95',
      'test/fixtures/v32/storage/dates.json':
          '44652a0e4383b5d30fc9a6a31d77626667e08d2be8fdb0d690f98701d9abce04',
      'test/fixtures/v32/backup-plain.json':
          'd0730fce884031ba24a534acd1fae85c709dc559a0ced7aebd02aa3332cda24c',
      'test/fixtures/v33/storage/pip.json':
          '1216f57cb8b6c82704e8ccc2021fff07cedab537d89192d09e5cc0d21c3ed56a',
      'test/fixtures/v33/backup-plain.json':
          '2bc6e63f3c454bec436e28e395eb301e75f431b5be8a1954c881e2c0a6a9e389',
      'test/fixtures/v34/backup-encrypted.zip':
          '4b3a021394e6fbc3fb342e3ec0018ff4f0e4ea44d9cd937af77778af9620fe8c',
      'test/fixtures/v34/backup-plain.zip':
          '5b2c48a218330089ceda53d04e82a0f81b6a502264d9505380e7422c2c195791',
      'test/fixtures/v34/storage/documents.json':
          '1f4dc7e1ecef4669db90d0841ce818c237b8691fecf99b5c1b34ff8a757b48c0',
      'test/fixtures/v34/storage/documents/1764000000000000-0':
          '05a02ee88b72aecc8828d521783ea716663dcb2a128ac8b60b71e8db44393b45',
      'test/fixtures/v34/storage/documents/1764000000000001-0':
          '10ec411c6491cee9d9ad3fc34eb1d8736581201dc7f2abf1b464fe53484b853a',
      'test/fixtures/v34/storage/documents/1764000000000002-0':
          'f95a23fda3f170c38ba4b68c6b0663e80d784e3762609afe0e53cb66c5deee1b',
      'test/fixtures/v34/storage/documents/1764000000000003-0':
          '9f2513ae5cd7858a328a7e8fb69900d3c8a0a63c47b808d53973d3aa8303f326',
      'test/fixtures/v34/storage/documents/1764000000000004-0':
          '9352f461c43393a0b2085266e9b4475dea3bdab8c17a07ce37faa21363036274',
      'test/fixtures/v35/storage/heart.json':
          '07799c2dc60e9e7a5047d7e04be4589e3b13998c65098649ee7552d18fcc0718',
      'test/fixtures/v35/backup-plain.zip':
          '26f48f80a6cd7f84c5c0c58df898ad782bc9e741bc3fa47a5e89b45a8993c635',
      'test/fixtures/v36/storage/people.json':
          '84e08481fb03fb70e28b8857aa0a248fe31441a3c9d05b919b58deace01d127b',
      'test/fixtures/v36/backup-plain.zip':
          '7e2c827c89d01801a02a13a3970967b77f14382c2f7d3ab00d5c70c913d9ee0b',
      'test/fixtures/v13/storage/settings.json':
          '1e242bfd16f75d65ac0703ef0d59a66ab08de645eb59e67e0fb378df5cf8b717',
      'test/fixtures/v8/storage/layout.json':
          'ea1852cc78ae61fb3570df641bd63de23c59f96b1d37f127c404b25466a551a6',
    };
    for (final MapEntry(key: path, value: hash) in expected.entries) {
      final digest = await Sha256().hash(File(path).readAsBytesSync());
      final hex =
          digest.bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
      expect(hex, hash, reason: '$path was changed');
    }
  });
}
