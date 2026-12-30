import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'dart:ffi';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';
import 'package:sqlite3/sqlite3.dart' as native;

void _trace(String stage) {
  if (const bool.fromEnvironment('BUDGET_BOSS_SMOKE')) {
    debugPrint('Vault status $stage');
  }
}

DynamicLibrary _cipherLibrary() => DynamicLibrary.open('libsqlcipher.so');

void loadCipher() {
  open.overrideFor(OperatingSystem.android, _cipherLibrary);
}

bool _plain(File file) {
  final handle = file.openSync();
  try {
    return String.fromCharCodes(handle.readSync(16)) == 'SQLite format 3\x00';
  } finally {
    handle.closeSync();
  }
}

String _literal(String hex) {
  if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) throw StateError('Invalid key');
  return '"x\'$hex\'"';
}

void _check(native.Database db) {
  if (db.select('PRAGMA cipher_version').isEmpty ||
      db.select('PRAGMA integrity_check').single.values.single != 'ok') {
    throw StateError('Database integrity check failed');
  }
}

// Only called before opening any app connection. Serialize both Flutter engines
// with a separate SQLite lock, released by the OS on process death.
void migrateToCipher(String path, String hex) {
  final key = _literal(hex);
  _trace('migration_lock');
  final guard = native.sqlite3.open('$path.lock');
  try {
    guard.execute('PRAGMA busy_timeout=30000');
    guard.execute('BEGIN IMMEDIATE');
    final original = File(path);
    if (!original.existsSync() || !_plain(original)) return;
    final stage = File('$path.encrypting');
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      final partial = File('${stage.path}$suffix');
      if (partial.existsSync()) partial.deleteSync();
    }
    stage.createSync(exclusive: true);
    _trace('migration_source');
    final db = native.sqlite3.open(path, mode: native.OpenMode.readWrite);
    late int version;
    try {
      _trace('migration_integrity');
      _check(db);
      version = db.userVersion;
      if (version < 1 || version > 5) throw StateError('Unsupported schema');
      _trace('migration_journal');
      // Android may persist WAL mode even after the old process exits.
      // The checkpoint must finish before replacing the SQLite file.
      if (db.select('PRAGMA journal_mode=DELETE').single.values.single !=
          'delete') {
        throw StateError('Busy database');
      }
      // Android's SQLite may leave a TRUNCATE/PERSIST journal from an
      // earlier connection. Let SQLite finalize a rollback transaction in
      // DELETE mode; write only the unchanged schema version.
      db.execute('BEGIN IMMEDIATE');
      db.execute('PRAGMA user_version=$version');
      db.execute('COMMIT');
      db.execute('PRAGMA temp_store=MEMORY');
      _trace('migration_attach');
      db.execute('ATTACH DATABASE ? AS encrypted KEY $key', [stage.path]);
      if (db.select('PRAGMA encrypted.journal_mode=DELETE').single.values.single !=
          'delete') {
        throw StateError('Busy staging database');
      }
      db.execute('BEGIN EXCLUSIVE');
      _trace('migration_export');
      db.select("SELECT sqlcipher_export('encrypted')");
      db.execute('PRAGMA encrypted.user_version=$version');
      _trace('migration_compare');
      for (final row in db.select(
        "SELECT name FROM main.sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
      )) {
        final table = '"${(row['name'] as String).replaceAll('"', '""')}"';
        for (final pair in [('main', 'encrypted'), ('encrypted', 'main')]) {
          if (db
              .select(
                'SELECT * FROM ${pair.$1}.$table EXCEPT SELECT * FROM ${pair.$2}.$table LIMIT 1',
              )
              .isNotEmpty) {
            throw StateError('Incomplete database copy');
          }
        }
      }
      db.execute('COMMIT');
      db.execute('DETACH DATABASE encrypted');
    } finally {
      db.dispose();
    }
    _trace('migration_verify');
    final copy = native.sqlite3.open(
      stage.path,
      mode: native.OpenMode.readOnly,
    );
    try {
      _trace('migration_copy_key');
      copy.execute('PRAGMA key=$key');
      _trace('migration_copy_integrity');
      _check(copy);
      _trace('migration_copy_version');
      if (copy.userVersion != version) {
        throw StateError('Encrypted copy schema verification failed');
      }
      _trace('migration_copy_header');
      if (_plain(stage)) {
        throw StateError('Encrypted copy header verification failed');
      }
      _trace('migration_copy_hmac');
      if (copy.select('PRAGMA cipher_integrity_check').isNotEmpty) {
        throw StateError('Encrypted copy HMAC verification failed');
      }
    } finally {
      copy.dispose();
    }
    _trace('migration_sidecars');
    for (final (base, name) in [(path, 'source'), (stage.path, 'stage')]) {
      for (final (suffix, kind) in [
        ('-journal', 'journal'),
        ('-wal', 'wal'),
        ('-shm', 'shm'),
      ]) {
        final sidecar = File('$base$suffix');
        if (!sidecar.existsSync()) continue;
        // A zero-length file has no recovery frames. Both DBs have been
        // integrity-checked and closed under the migration guard.
        if (sidecar.lengthSync() == 0) {
          _trace('migration_empty_sidecar');
          sidecar.deleteSync();
        } else {
          _trace('migration_${name}_$kind');
          throw StateError('Database sidecar present');
        }
      }
    }
    _trace('migration_replace');
    stage.renameSync(path);
  } finally {
    guard.dispose();
  }
}

// A top-level callback receives only sendable values. Avoid capturing a
// database service, in-flight Future, or platform channel in an isolate closure.
void _migrateWallet((String, String) request) {
  loadCipher();
  migrateToCipher(request.$1, request.$2);
}

// A platform message can be backed by read-only engine memory. Consume it
// without writing to the borrowed buffer. The native owner clears its copy.
String encodeWalletKey(Uint8List? bytes) {
  if (bytes == null || bytes.length != 32) {
    throw StateError('Key unavailable');
  }
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

Future<Database> openWallet(
  String path,
  OnDatabaseCreateFn create,
  OnDatabaseVersionChangeFn upgrade,
) async {
  if (!Platform.isAndroid) {
    return openDatabase(path, version: 5, onCreate: create, onUpgrade: upgrade);
  }
  var stage = 'directory';
  try {
    final file = File(path);
    await file.parent.create(recursive: true);
    final provision = !await file.exists() || _plain(file);
    stage = 'envelope';
    final bytes = await const MethodChannel(
      'budget_boss/vault',
    ).invokeMethod<Uint8List>('open', provision);
    stage = 'encoding';
    final hex = encodeWalletKey(bytes);
    stage = 'migration';
    if (provision && await file.exists()) {
      await compute(_migrateWallet, (path, hex));
    }
    stage = 'connection';
    final db = await openCipherWallet(path, hex, create, upgrade);
    _trace('ready');
    return db;
  } catch (error) {
    // Only fixed stage labels, never native messages or SQL arguments.
    _trace(stage);
    if (error is MissingPluginException) _trace('registration');
    if (error is PlatformException) _trace('platform');
    if (error is ArgumentError) _trace('argument');
    if (error is FileSystemException) _trace('filesystem');
    // SQL errors can include statements, including a key pragma.
    throw StateError('Unable to open secure storage');
  }
}

Future<Database> openCipherWallet(
  String path,
  String hex,
  OnDatabaseCreateFn create,
  OnDatabaseVersionChangeFn upgrade,
) {
  final factory = createDatabaseFactoryFfi(ffiInit: loadCipher);
  return factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 5,
      singleInstance: false,
      onConfigure: (db) async {
        _trace('configure');
        try {
          await db.execute('PRAGMA key=${_literal(hex)}');
        } catch (_) {
          // sqflite may print exceptions thrown by onConfigure.
          throw StateError('Secure database configuration failed');
        }
        if ((await db.rawQuery('PRAGMA cipher_version')).isEmpty) {
          throw StateError('SQLCipher unavailable');
        }
        _trace('cipher');
        await db.execute('PRAGMA busy_timeout=10000');
        await db.rawQuery('SELECT count(*) FROM sqlite_master');
      },
      onCreate: (db, version) async {
        _trace('schema');
        await create(db, version);
      },
      onUpgrade: upgrade,
    ),
  );
}
