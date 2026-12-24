// Synthetic QA-only executable. No product import, device API, network or key store.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

const _assetSha = 'c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f';
const _cipher = '4.22.0 community';
const _scope = 'synthetic-scope-only';
const _operation = 'synthetic-operation-only';
const _payload = 'synthetic-opaque-probe-payload-only';
const _receipt = 'synthetic-opaque-probe-receipt-only';

void _require(bool condition) {
  if (!condition) throw StateError('Synthetic probe invariant failed');
}

// Only the reviewed Linux x64 AOT bundle path is accepted. This supplements,
// and does not replace, external lock, artifact and attestation verification.
String _verifyBundle() {
  _require(Platform.isLinux && Abi.current() == Abi.linuxX64);
  final executable = File(Platform.resolvedExecutable);
  _require(executable.parent.path.endsWith('/bin') &&
      executable.uri.pathSegments.last == 'probe');
  final bundle = executable.parent.parent;
  _require(FileSystemEntity.typeSync(executable.parent.path, followLinks: false) ==
      FileSystemEntityType.directory);
  final binEntries = executable.parent.listSync(followLinks: false);
  _require(binEntries.length == 1 && binEntries.single.path == executable.path &&
      FileSystemEntity.typeSync(executable.path, followLinks: false) ==
          FileSystemEntityType.file);
  final bundleEntries = bundle.listSync(followLinks: false);
  _require(bundleEntries.length == 2 &&
      bundleEntries.map((entry) => entry.path).toSet().containsAll([
        '${bundle.path}/bin', '${bundle.path}/lib',
      ]));
  final lib = Directory('${bundle.path}/lib');
  _require(FileSystemEntity.typeSync(lib.path, followLinks: false) ==
      FileSystemEntityType.directory);
  final entries = lib.listSync(followLinks: false);
  _require(entries.length == 2 && entries.every((entry) =>
      entry is File && FileSystemEntity.typeSync(entry.path, followLinks: false) ==
          FileSystemEntityType.file));
  // Dart 3.14 Linux CLI builds use a pinned SDK launcher in bin/probe and
  // a freshly compiled ELF AOT snapshot in lib/libdartaotprobe.so. The sole
  // *other* file must be the exact independently attested native cipher.
  final snapshot = File('${lib.path}/libdartaotprobe.so');
  _require(entries.where((entry) => entry.path == snapshot.path).length == 1);
  _require(snapshot.lengthSync() >= 64 && snapshot.lengthSync() <= 64 * 1024 * 1024);
  final handle = snapshot.openSync();
  try {
    final header = handle.readSync(64);
    _require(header.length == 64 &&
        header[0] == 0x7f && header[1] == 0x45 &&
        header[2] == 0x4c && header[3] == 0x46 &&
        header[4] == 2 && header[5] == 1 && header[6] == 1 &&
        header[16] == 3 && header[17] == 0 &&
        header[18] == 0x3e && header[19] == 0);
  } finally {
    handle.closeSync();
  }
  final native = entries.singleWhere((entry) => entry.path != snapshot.path) as File;
  _require(native.lengthSync() > 0 && native.lengthSync() <= 12000000);
  _require(sha256.convert(native.readAsBytesSync()).toString() == _assetSha);
  return native.resolveSymbolicLinksSync();
}

// Linux host-only: confirm that the exact audited bundled library has an
// executable mapping after sqlite3 opens, and reject another SQLite/Cipher
// library mapping. Do not emit the maps contents or any path.
void _verifyLoadedNative(String expected) {
  final mapping = RegExp(r'^[0-9a-f]+-[0-9a-f]+\s+([rwxps-]{4})\s+[0-9a-f]+\s+[0-9a-f]+:[0-9a-f]+\s+[0-9]+(?:\s+(.*))?$');
  var executableMapping = false;
  for (final line in File('/proc/self/maps').readAsLinesSync()) {
    final match = mapping.firstMatch(line);
    _require(match != null);
    final path = match![2];
    if (path == null || !path.startsWith('/')) continue;
    final basename = path.substring(path.lastIndexOf('/') + 1).toLowerCase();
    final namedSqlite = basename.contains('sqlite') || basename.contains('sqlcipher');
    if (path == expected) {
      _require(FileSystemEntity.typeSync(path, followLinks: false) == FileSystemEntityType.file);
      _require(File(path).resolveSymbolicLinksSync() == expected);
      executableMapping = executableMapping || match[1]!.contains('x');
    } else if (namedSqlite || path.startsWith('$expected ')) {
      // Any alternate named SQLite/Cipher path (including a deleted mapping,
      // escaped alias or system library) is conservatively a blocker.
      _require(false);
    }
  }
  _require(executableMapping);
}

Object? _scalar(sql.Database db, String statement) {
  final rows = db.select(statement);
  _require(rows.length == 1 && rows.columnNames.length == 1);
  return rows.single[rows.columnNames.single];
}

void _requireCipher(sql.Database db) {
  _require(_scalar(db, 'PRAGMA cipher_version') == _cipher);
}

void _quietNative(sql.Database db) {
  _requireCipher(db);
  // SQLCipher 4.22.0 native logging is process-global and may default to
  // stderr. Set and read it back before generating any key or touching disk.
  _require(_scalar(db, 'PRAGMA cipher_log_level = NONE') == 'NONE');
  _require(_scalar(db, 'PRAGMA cipher_log = OFF') == '0'); // SQLITE_OK as TEXT.
  _require(_scalar(db, 'PRAGMA cipher_log_level') == 'NONE');
}

void _requireQuietNative(sql.Database db) {
  _requireCipher(db);
  _require(_scalar(db, 'PRAGMA cipher_log_level') == 'NONE');
}

void _key(sql.Database db, Uint8List key) {
  _requireQuietNative(db); // These library-only pragmas do not read database pages.
  _require(key.length == 32);
  final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  // The random host fixture key is never serialized, returned or logged.
  // PRAGMA creates a managed String transiently; this is NOT a production key API.
  db.execute('PRAGMA key = "x\'$hex\'"');
  _require(_scalar(db, 'SELECT count(*) FROM sqlite_master') is int);
  _require(_scalar(db, 'PRAGMA cipher_status') == '1');
  _require(_scalar(db, 'PRAGMA cipher_provider') == 'openssl');
  _require(_scalar(db, 'PRAGMA cipher_use_hmac') == '1');
  _require(_scalar(db, 'PRAGMA cipher_plaintext_header_size') == '0');
  db.execute('PRAGMA cipher_memory_security = ON');
  db.execute('PRAGMA temp_store = MEMORY');
}

void _integrity(sql.Database db) {
  _requireCipher(db);
  _require(db.select('PRAGMA cipher_integrity_check').isEmpty);
  _require(_scalar(db, 'PRAGMA integrity_check') == 'ok');
}

void _journalSettings(sql.Database db) {
  _require(_scalar(db, 'PRAGMA journal_mode = DELETE') == 'delete');
  db.execute('PRAGMA synchronous = EXTRA');
  _require(_scalar(db, 'PRAGMA synchronous') == 3);
  db.execute('PRAGMA busy_timeout = 0');
}

// Open a fresh guarded native connection. The probe never opens imported files
// or accepts paths/keys from callers.
sql.Database _open(File file, Uint8List key) {
  _require(FileSystemEntity.typeSync(file.path, followLinks: false) ==
      FileSystemEntityType.file);
  final db = sql.sqlite3.open(file.path, mode: sql.OpenMode.readWrite);
  try {
    _key(db, key);
    _journalSettings(db);
    return db;
  } catch (_) {
    db.close();
    rethrow;
  }
}

// Deliberately tiny generated-less Drift database (no product schema or model).
final class _ProbeDatabase extends GeneratedDatabase {
  _ProbeDatabase(QueryExecutor executor) : super(executor);
  @override
  int get schemaVersion => 1;
  @override
  Iterable<TableInfo> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => customStatement('''
      CREATE TABLE probe(
        scope_tag TEXT NOT NULL PRIMARY KEY,
        operation_tag TEXT NOT NULL UNIQUE,
        payload_tag TEXT NOT NULL,
        state TEXT NOT NULL CHECK (state IN ('prepared','reserved','claimed','observed')),
        receipt_tag TEXT,
        CHECK ((state='observed') = (receipt_tag IS NOT NULL))
      ) STRICT
    '''),
  );
}

Future<void> _createWithDrift(File file, Uint8List key) async {
  final database = _ProbeDatabase(NativeDatabase(file, logStatements: false, setup: (native) {
    _key(native, key);
    _journalSettings(native);
  }));
  try {
    await database.customStatement(
      'INSERT INTO probe VALUES (?,?,?,\'prepared\',NULL)',
      [_scope, _operation, _payload],
    );
    final row = await database.customSelect('SELECT state FROM probe').getSingle();
    _require(row.read<String>('state') == 'prepared');
  } finally {
    await database.close();
  }
}

void _state(sql.Database db, String state, {String? receipt}) {
  final rows = db.select('SELECT * FROM probe');
  _require(rows.length == 1);
  final row = rows.single;
  _require(row['scope_tag'] == _scope && row['operation_tag'] == _operation &&
      row['payload_tag'] == _payload && row['state'] == state &&
      row['receipt_tag'] == receipt);
}

// Actual SQLite CAS under an explicit transaction, with immutable exact tags.
// No dispatch exists: this is a host transaction/readback fixture only.
int _change(sql.Database db, String from, String to, String payload,
    {String? receipt}) {
  db.execute('''
    UPDATE probe SET state=?, receipt_tag=?
    WHERE scope_tag=? AND operation_tag=? AND payload_tag=? AND state=?
    ''', [to, receipt, _scope, _operation, payload, from]);
  return db.updatedRows;
}

int _commitChange(sql.Database db, String from, String to, String payload,
    {String? receipt}) {
  db.execute('BEGIN IMMEDIATE');
  try {
    final changed = _change(db, from, to, payload, receipt: receipt);
    db.execute('COMMIT');
    return changed;
  } catch (_) {
    db.execute('ROLLBACK');
    rethrow;
  }
}

void _notPlain(File file) {
  final bytes = file.readAsBytesSync();
  _require(bytes.isNotEmpty);
  // Checks exact known synthetic sentinels, not absence of all plaintext.
  for (final tag in ['SQLite format 3\u0000', _scope, _operation, _payload, _receipt]) {
    final needle = utf8.encode(tag);
    for (var i = 0; i + needle.length <= bytes.length; i++) {
      var match = true;
      for (var j = 0; j < needle.length; j++) {
        if (bytes[i + j] != needle[j]) { match = false; break; }
      }
      _require(!match);
    }
  }
}

void _transactions(File file, Uint8List key) {
  final first = _open(file, key);
  try {
    final second = _open(file, key);
    try {
      _state(first, 'prepared');
      first.execute('BEGIN IMMEDIATE');
      try {
        _require(_change(first, 'prepared', 'reserved', _payload) == 1);
        final journal = File('${file.path}-journal');
        _require(journal.existsSync());
        _notPlain(journal);
        var blocked = false;
        try {
          second.execute('BEGIN IMMEDIATE');
          second.execute('ROLLBACK');
        } on sql.SqliteException catch (error) {
          blocked = error.resultCode == 5; // SQLITE_BUSY.
        }
        _require(blocked);
      } finally {
        first.execute('ROLLBACK');
      }
      _state(second, 'prepared');
      _require(_commitChange(second, 'prepared', 'reserved', 'substituted') == 0);
      _require(_commitChange(first, 'prepared', 'reserved', _payload) == 1);
      _state(second, 'reserved');
      _require(_commitChange(second, 'prepared', 'reserved', _payload) == 0);
      _require(_commitChange(second, 'reserved', 'claimed', _payload) == 1);
      _require(_commitChange(first, 'reserved', 'claimed', _payload) == 0);
      _state(first, 'claimed');
    } finally {
      second.close();
    }
  } finally {
    first.close();
  }
  final reopened = _open(file, key);
  try {
    _state(reopened, 'claimed');
    _require(_commitChange(reopened, 'reserved', 'claimed', _payload) == 0);
    _require(_commitChange(reopened, 'claimed', 'observed', 'substituted',
        receipt: _receipt) == 0);
    _require(_commitChange(reopened, 'claimed', 'observed', _payload,
        receipt: _receipt) == 1);
    _require(_commitChange(reopened, 'claimed', 'observed', _payload,
        receipt: 'substituted') == 0);
    _state(reopened, 'observed', receipt: _receipt);
    _integrity(reopened);
  } finally {
    reopened.close();
  }
}

void _refusesRead(File file, Uint8List? key) {
  final before = sha256.convert(file.readAsBytesSync()).toString();
  final db = sql.sqlite3.open(file.path, mode: sql.OpenMode.readOnly);
  var refused = false;
  try {
    _requireQuietNative(db);
    if (key != null) {
      _key(db, key);
    }
    db.select('SELECT * FROM probe');
  } on sql.SqliteException catch (error) {
    refused = error.resultCode == 26 || error.resultCode == 11; // NOTADB/CORRUPT.
  } finally {
    db.close();
  }
  _require(refused);
  _require(sha256.convert(file.readAsBytesSync()).toString() == before);
}

Future<void> main(List<String> args) async {
  var stage = 'bundle';
  Directory? scratch;
  Uint8List? key, wrong;
  try {
    _require(args.isEmpty);
    final expectedNative = _verifyBundle();
    stage = 'native-cipher';
    final memory = sql.sqlite3.openInMemory();
    try {
      _verifyLoadedNative(expectedNative);
      _quietNative(memory);
    } finally {
      memory.close();
    }
    stage = 'synthetic-key';
    final random = Random.secure();
    final actualKey = key = Uint8List.fromList(List.generate(32, (_) => random.nextInt(256)));
    final wrongKey = wrong = Uint8List.fromList(actualKey);
    wrongKey[0] ^= 1;
    scratch = Directory.systemTemp.createTempSync('eduverse-sqlcipher-probe-');
    final file = File('${scratch.path}/probe.db');
    _require(!file.existsSync());
    stage = 'drift-create';
    await _createWithDrift(file, actualKey);
    _notPlain(file);
    stage = 'two-connection-cas';
    _transactions(file, actualKey);
    _notPlain(file);
    stage = 'negative-read';
    _refusesRead(file, null);
    _refusesRead(file, wrongKey);
    final corrupted = file.copySync('${scratch.path}/tampered.db');
    final bytes = corrupted.readAsBytesSync();
    _require(bytes.length > 256);
    bytes[256] ^= 1;
    corrupted.writeAsBytesSync(bytes, flush: true);
    _refusesRead(corrupted, actualKey);
    stage = 'final-reopen';
    final finalDb = _open(file, actualKey);
    try {
      _state(finalDb, 'observed', receipt: _receipt);
      _integrity(finalDb);
    } finally {
      finalDb.close();
    }
    _notPlain(file);
    _require(scratch.listSync().every((entry) => entry.path == file.path ||
        entry.path == corrupted.path));
    stdout.writeln('Synthetic SQLCipher host-only probe passed.');
  } catch (_) {
    // SqliteException can include statement parameters; never emit it or a
    // stack trace, even though this executable handles synthetic keys only.
    stdout.writeln('Synthetic SQLCipher host-only probe failed at $stage.');
    exitCode = 1;
  } finally {
    if (key != null) key.fillRange(0, key.length, 0);
    if (wrong != null) wrong.fillRange(0, wrong.length, 0);
    try {
      scratch?.deleteSync(recursive: true);
    } catch (_) {
      stdout.writeln('Synthetic scratch cleanup failed.');
      exitCode = 1;
    }
  }
}
