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
      expect(await db.getVersion(), 7);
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
      original.userVersion = 7;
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
    'migrate current v7 schema with balances, wallet assignment, budgets, savings and legacy SMS',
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
      await old.execute("INSERT INTO custom_accounts VALUES('csh','Cash',0,5000,0)");
      final rows = {
        for (final t in [
          'transactions',
          'budgets',
          'savings_goals',
          'wallet_balance_snapshots',
          'categories',
          'custom_accounts',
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

  test('encrypted v4 upgrades additively through v7', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/wallet.db';
    final old = sqlite3.open(path);
    old.userVersion = 4;
    old.execute("CREATE TABLE categories(id TEXT PRIMARY KEY,name TEXT,icon TEXT,color INTEGER,isCustom INTEGER,keywords TEXT)");
    old.execute("INSERT INTO categories VALUES('cat_1','Food','restaurant',1,0,'')");
    old.execute("CREATE TABLE transactions(id TEXT PRIMARY KEY,amount REAL,type INTEGER,categoryId TEXT,merchant TEXT,date TEXT,balance REAL,provider INTEGER,rawSms TEXT,smsSubscriptionId INTEGER,assignedWalletId TEXT,notes TEXT)");
    old.execute("INSERT INTO transactions VALUES('old',14.35,0,'cat_1','Shop','2025-01-01',99.5,1,'legacy sms',42,'wallet2','note')");
    old.execute("CREATE TABLE budgets(id TEXT PRIMARY KEY, amount REAL)");
    old.execute("INSERT INTO budgets VALUES('budget',200)");
    old.dispose();
    migrateToCipher(path, key);
    final secure = await openCipherWallet(path, key, (_, _) async => fail('recreated'),
      (db, previous, next) async {
        expect(previous, 4);
        expect(next, 7);
        await DatabaseService.upgradeFinanceSchema(db);
        // The old fixture lacks the isManual column of the actual v4 schema.
        await db.execute("ALTER TABLE transactions ADD COLUMN isManual INTEGER DEFAULT 0");
        await DatabaseService.upgradeReceiptSchema(db);
        await db.execute('CREATE TABLE wallet_balance_snapshots(walletId TEXT PRIMARY KEY, balance REAL NOT NULL, reportedAt INTEGER NOT NULL)');
        await DatabaseService.upgradeBalanceHistorySchema(db);
      });
    final record = (await secure.query('transactions')).single;
    expect(record['amount'], 14.35);
    expect(record['rawSms'], 'legacy sms');
    expect(record['smsSubscriptionId'], 42);
    expect(record['assignedWalletId'], 'wallet2');
    expect(record['kind'], 0);
    expect(record['feeAmount'], 0.0);
    expect(record['linkedTransactionId'], isNull);
    expect(await secure.getVersion(), 7);
    expect((await secure.query('budgets')).single['amount'], 200);
    expect((await secure.query('categories')).length, 2);
    expect(await secure.query('custom_accounts'), isEmpty);
    await secure.close();
  }, skip: Platform.environment['TEST_SQLCIPHER'] != '1');

  test('encrypted v5 receipt migration preserves financial rows and hashes', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/wallet.db';
    final old = sqlite3.open(path);
    old.userVersion = 5;
    old.execute("CREATE TABLE transactions(id TEXT PRIMARY KEY,amount REAL,type INTEGER,merchant TEXT,date TEXT,provider INTEGER,rawSms TEXT,smsSubscriptionId INTEGER,isManual INTEGER DEFAULT 0,notes TEXT,kind INTEGER DEFAULT 0,linkedTransactionId TEXT)");
    old.execute("INSERT INTO transactions VALUES('keep',16,1,'Edited','2026-12-03',0,'sha256:old',42,0,'private note',0,NULL)");
    old.execute("CREATE TABLE savings_goals(id TEXT PRIMARY KEY, currentAmount REAL)");
    old.execute("INSERT INTO savings_goals VALUES('goal',45)");
    old.dispose();
    migrateToCipher(path, key);
    final secure = await openCipherWallet(path, key, (_, _) async => fail('recreated'),
      (db, previous, next) async {
        expect(previous, 5);
        expect(next, 7);
        await DatabaseService.upgradeReceiptSchema(db);
        await db.execute('CREATE TABLE wallet_balance_snapshots(walletId TEXT PRIMARY KEY, balance REAL NOT NULL, reportedAt INTEGER NOT NULL)');
        await DatabaseService.upgradeBalanceHistorySchema(db);
      });
    final retained = (await secure.query('transactions')).single;
    expect(retained['id'], 'keep');
    expect(retained['amount'], 16);
    expect(retained['notes'], 'private note');
    expect(retained['rawSms'], 'sha256:old');
    expect(retained['smsReceiptKey'], isNull);
    expect((await secure.query('savings_goals')).single['currentAmount'], 45);
    await secure.close();
  }, skip: Platform.environment['TEST_SQLCIPHER'] != '1');

  test('encrypted v6 migration copies the prior balance snapshot without changing financial rows', () async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/wallet.db';
    final old = sqlite3.open(path);
    old.userVersion = 6;
    old.execute("CREATE TABLE wallet_balance_snapshots(walletId TEXT PRIMARY KEY, balance REAL NOT NULL, reportedAt INTEGER NOT NULL)");
    old.execute("INSERT INTO wallet_balance_snapshots VALUES('mtn:17',12.53,1000)");
    old.execute("CREATE TABLE transactions(id TEXT PRIMARY KEY, amount REAL, smsReceiptKey TEXT)");
    old.execute("INSERT INTO transactions VALUES('record',5,'existing-key')");
    old.dispose();
    migrateToCipher(path, key);
    final secure = await openCipherWallet(path, key, (_, _) async => fail('recreated'),
      (db, previous, next) async {
        expect(previous, 6);
        expect(next, 7);
        await DatabaseService.upgradeBalanceHistorySchema(db);
      });
    expect(await secure.query('wallet_balance_history'), await secure.query('wallet_balance_snapshots'));
    expect((await secure.query('transactions')).single['smsReceiptKey'], 'existing-key');
    expect(await secure.getVersion(), 7);
    await secure.close();
  }, skip: Platform.environment['TEST_SQLCIPHER'] != '1');

  test('unknown schema is never replaced', () {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final path = '${dir.path}/future.db';
    final db = sqlite3.open(path);
    db.userVersion = 8;
    db.dispose();
    final before = File(path).readAsBytesSync();
    expect(() => migrateToCipher(path, key), throwsStateError);
    expect(File(path).readAsBytesSync(), before);
  });
}
