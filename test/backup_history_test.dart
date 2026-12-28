import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:saba_vip_contracting/data/offline_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Directory temp;
  late OfflineStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    temp = await Directory.systemTemp.createTemp('soora_backup_history_');
    final target = File('${temp.path}/history.sqlite');
    await File('assets/db/seed.sqlite').copy(target.path);
    store = await OfflineStore.openAt(target.path);
  });

  tearDown(() async {
    await store.db.close();
    await temp.delete(recursive: true);
  });

  test('backup and restore events are stored newest first with metadata',
      () async {
    expect(await store.backupHistory(), isEmpty);
    await store.recordBackup(
      fileName: 'first.svb',
      bytes: 1234,
      sha256: 'a' * 64,
    );
    await store.recordBackup(
      fileName: 'second.svb',
      bytes: 2048,
      sha256: 'b' * 64,
    );
    await store.recordRestore(fileName: 'second.svb', sha256: 'b' * 64);
    final history = await store.backupHistory();
    expect(history, hasLength(3));
    expect(history.first['type'], 'RESTORE');
    expect(history.first['rollback_kept'], isTrue);
    expect(history[1]['type'], 'BACKUP');
    expect(history[1]['file'], 'second.svb');
    expect(history[1]['bytes'], 2048);
    expect(history[1]['schema_version'], OfflineStore.databaseVersion);
    expect(history.last['file'], 'first.svb');
    expect((history[1]['at'] as String).isNotEmpty, isTrue);
  });

  test('history is bounded and an empty or cleanup case never blocks screen',
      () async {
    for (var i = 0; i < OfflineStore.maxBackupHistory + 5; i++) {
      await store.recordBackup(
        fileName: 'backup-$i.svb',
        bytes: i + 1,
        sha256: 'c' * 64,
      );
    }
    final history = await store.backupHistory();
    expect(history, hasLength(OfflineStore.maxBackupHistory));
    expect(history.first['file'],
        'backup-${OfflineStore.maxBackupHistory + 4}.svb');
    expect(history.last['file'], 'backup-5.svb');

    // A cleared table reports no history; the next event is recorded normally.
    await store.db.delete('backup_history');
    expect(await store.backupHistory(), isEmpty);
    await store.recordBackup(fileName: 'fresh.svb', bytes: 1, sha256: 'd' * 64);
    expect((await store.backupHistory()).single['file'], 'fresh.svb');
  });
}
