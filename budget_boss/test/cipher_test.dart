import 'dart:typed_data';
import 'package:budget_boss/services/database_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;
import 'dart:io';
import 'package:budget_boss/services/encrypted_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  final key = 'ab' * 32;
  test('accepts a read-only platform key and rejects incomplete envelopes', () {
    final bytes = Uint8List.fromList(List.filled(32, 171)).asUnmodifiableView();
    expect(encodeWalletKey(bytes), key);
    expect(() => encodeWalletKey(null), throwsStateError);
    expect(() => encodeWalletKey(Uint8List(31)), throwsStateError);
  });
  test(
    'new encrypted wallet writes persist after a close and reopen',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/wallet.db';
      final db = await openCipherWallet(path, key, (db, version) async {
        await db.execute(
          'CREATE TABLE categories (id TEXT PRIMARY KEY, name TEXT)',
        );
        await db.insert('categories', {'id': 'a', 'name': 'first launch'});
      }, (_, _, _) async => fail('unexpected upgrade'));
      expect(await db.getVersion(), 4);
      await db.close();
      expect(
        String.fromCharCodes(File(path).readAsBytesSync()),
        isNot(contains('first launch')),
      );
      final reopened = await openCipherWallet(
        path,
        key,
        (_, _) async => fail('unexpected create'),
        (_, _, _) async => fail('unexpected upgrade'),
      );
      expect(
        (await reopened.query('categories')).single['name'],
        'first launch',
      );
      await reopened.close();
    },
    skip: Platform.environment['TEST_SQLCIPHER'] != '1',
  );

  test(
    'SQLCipher migration verifies data, rejects wrong key and resumes staging',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/wallet.db';
      final original = sqlite3.open(path);
      // Android's previous sqflite backend may leave WAL mode enabled.
      expect(original.select('PRAGMA journal_mode=WAL').single.values.single, 'wal');
      original.userVersion = 4;
      const tables = [
        'transactions',
        'categories',
        'savings_goals',
        'budgets',
        'wallet_balance_snapshots',
      ];
      for (final table in tables) {
        original.execute(
          'CREATE TABLE $table(id TEXT PRIMARY KEY, value REAL, notes TEXT)',
        );
        original.execute(
          "INSERT INTO $table VALUES ('private-record',12.50,NULL)",
        );
      }
      original.dispose();
      // The platform's rollback journal may still exist but be empty.
      File('$path-journal').writeAsBytesSync([]);
      File('$path.encrypting').writeAsStringSync('interrupted');
      migrateToCipher(path, key);
      migrateToCipher(path, key);
      expect(
        String.fromCharCodes(File(path).readAsBytesSync()),
        isNot(contains('private-record')),
      );
      final bad = sqlite3.open(path);
      bad.execute('PRAGMA key="x\'${'cd' * 32}\'"');
      expect(
        () => bad.select('SELECT * FROM transactions'),
        throwsA(isA<SqliteException>()),
      );
      bad.dispose();
      final db = await openCipherWallet(
        path,
        key,
        (_, _) async => fail('unexpected creation'),
        (_, _, _) async => fail('unexpected upgrade'),
      );
      for (final table in tables) {
        expect(await db.query(table), [
          {'id': 'private-record', 'value': 12.5, 'notes': null},
        ]);
      }
      await db.close();
    },
    skip: Platform.environment['TEST_SQLCIPHER'] != '1',
  );
  test(
    'migrate real v4 schema with balances, wallet assignment, budgets, savings and legacy SMS',
    () async {
      final dir = Directory.systemTemp.createTempSync();
      addTearDown(() => dir.deleteSync(recursive: true));
      ffi.databaseFactory = ffi.databaseFactoryFfi;
      await ffi.databaseFactory.setDatabasesPath(dir.path);
      final service = DatabaseService();
      final old = await service.database;
      await old.execute(
        "INSERT INTO transactions(id,amount,type,categoryId,merchant,date,balance,provider,rawSms,smsSubscriptionId,assignedWalletId,notes) VALUES('a',14.35,0,'cat_1','Shop','2025-01-01',99.50,1,'legacy sms',42,'wallet2','sample')",
      );
      await old.execute(
        "INSERT INTO budgets(id,categoryId,amount,period,startDate,endDate,spent) VALUES('b','cat_1',200,1,'2025-01-01','2025-01-31',14.35)",
      );
      await old.execute(
        "INSERT INTO savings_goals(id,name,targetAmount,currentAmount,createdDate) VALUES('c','Reserve',2000,300,'2025-01-01')",
      );
      await old.execute(
        "INSERT INTO wallet_balance_snapshots VALUES ('wallet2',99.50,12345)",
      );
      final rows = {
        for (final t in [
          'transactions',
          'budgets',
          'savings_goals',
          'wallet_balance_snapshots',
          'categories',
        ])
          t: await old.query(t, orderBy: 'rowid'),
      };
      final path = old.path;
      await service.close();
      migrateToCipher(path, key);
      final secure = await openCipherWallet(
        path,
        key,
        (_, _) async => fail('recreated'),
        (_, _, _) async => fail('upgraded'),
      );
      for (final t in rows.keys) {
        expect(await secure.query(t, orderBy: 'rowid'), rows[t]);
      }
      await secure.close();
    },
    skip: Platform.environment['TEST_SQLCIPHER'] != '1',
  );

  test('unknown schema is never replaced', () {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/future.db';
    final db = sqlite3.open(path);
    db.userVersion = 5;
    db.dispose();
    final before = File(path).readAsBytesSync();
    expect(() => migrateToCipher(path, key), throwsStateError);
    expect(File(path).readAsBytesSync(), before);
  });
}
