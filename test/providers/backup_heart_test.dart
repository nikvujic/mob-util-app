import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:the_app/core/app_info.dart';
import 'package:the_app/data/app_storage.dart';
import 'package:the_app/data/backup.dart';
import 'package:the_app/data/backup_files.dart';
import 'package:the_app/models/document_item.dart';
import 'package:the_app/models/heart.dart';
import 'package:the_app/providers/backup_provider.dart';
import 'package:the_app/providers/documents_provider.dart';
import 'package:the_app/providers/heart_provider.dart';

import '../helpers.dart';

/// Measurements in backups: round trip, restored whole and in part, left
/// alone by a backup from before them.
void main() {
  late ProviderContainer container;
  late FakeBackupFiles files;

  setUp(() {
    files = FakeBackupFiles();
    container = ProviderContainer(overrides: [
      appStorageProvider.overrideWithValue(AppStorage.inMemory()),
      appVersionProvider.overrideWithValue('2.15.0 (173)'),
      backupFilesProvider.overrideWithValue(files),
    ]);
    addTearDown(container.dispose);
  });

  HeartReading reading(String id, int day, int pulse) =>
      HeartReading(id: id, at: DateTime(2026, 12, day, 8), pulse: pulse);

  HeartBook book() => container.read(heartProvider);
  void set(List<HeartReading> readings) =>
      container.read(heartProvider.notifier).replaceAll(HeartBook(readings));

  Future<RestorableBackup> exported() async {
    await container.read(backupExporterProvider).export();
    return (container.read(backupImporterProvider).read(files.saved.last.bytes)
            as PlainPick)
        .backup;
  }

  test('exported and restored whole, with Undo; beside a document', () async {
    final all = [reading('a', 1, 60), reading('b', 2, 70)];
    set(all);
    container.read(documentsProvider.notifier).save(DocItem(
        id: 'd',
        kind: DocKind.document,
        name: 'Passport',
        createdAt: DateTime(2026, 12, 1)));
    final backup = await exported();
    expect(backup.heart, book().readings);
    set([reading('c', 3, 80)]);
    final undo = await container.read(backupImporterProvider).restore(backup);
    expect(book().readings.map((r) => r.id), ['b', 'a']);
    await container.read(backupImporterProvider).undo(undo!);
    expect(book().readings.map((r) => r.id), ['c']);
  });

  test('in part: added in their place; one still here is left as it is',
      () async {
    set([reading('a', 1, 60), reading('b', 2, 70), reading('x', 4, 90)]);
    final backup = await exported();
    set([reading('b', 2, 75), reading('c', 3, 80)]);
    final done =
        await container.read(backupImporterProvider).restorePart(backup, {
      BackupPart.heart: {'a', 'b'},
    });
    expect((done!.added, done.copies, done.skipped), (1, 0, 1));
    expect([for (final r in book().readings) (r.id, r.pulse)],
        [('c', 80), ('b', 75), ('a', 60)]);
  });

  test('a backup from before them leaves them be', () async {
    set([reading('a', 1, 60)]);
    final old = Backup(
      createdAt: DateTime(2026, 12, 1),
      appVersion: '2.14.2 (172)',
      notes: const [],
      shopItems: const [],
    );
    final pick = container.read(backupImporterProvider).read(await old.zip());
    await container
        .read(backupImporterProvider)
        .restore((pick as PlainPick).backup);
    expect(book().readings, hasLength(1));
  });
}
