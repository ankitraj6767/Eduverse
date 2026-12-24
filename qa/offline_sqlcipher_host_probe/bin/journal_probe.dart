// QA-only real Linux process/transaction fixture. No product imports.
// The private worker protocol is intended only for the exact one-use host gate.
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

const _assetSha = 'c09f57de6f0652fd7470d7acda7aa160f3478ca4fb5dbf9aa5a9fe38b1132e8f';
const _cipher = '4.22.0 community';

void _require(bool condition) {
  if (!condition) throw StateError('Synthetic probe invariant failed');
}

// Only the reviewed Linux x64 AOT bundle path is accepted. This supplements,
// and does not replace, external lock, artifact and attestation verification.
String _verifyBundle() {
  _require(Platform.isLinux && Abi.current() == Abi.linuxX64);
  final executable = File(Platform.resolvedExecutable);
  _require(executable.parent.path.endsWith('/bin') &&
      executable.uri.pathSegments.last == 'journal_probe');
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
  // Dart 3.14 Linux CLI builds use a pinned SDK launcher in bin/journal_probe and
  // a freshly compiled ELF AOT snapshot in lib/libdartaotjournal_probe.so. The sole
  // *other* file must be the exact independently attested native cipher.
  final snapshot = File('${lib.path}/libdartaotjournal_probe.so');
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


const _scope = 'synthetic-journal-scope';
const _operation = 'synthetic-journal-operation';
const _payload = 'synthetic-journal-payload';
const _peer = 'synthetic-journal-peer';
const _peerPayload = 'synthetic-peer-payload';
const _timeout = Duration(seconds: 20);
enum _Mode { reserveBefore, reserveAfter, reserveNormal,
  claimBefore, claimAfter, claimNormal, claimHold }
bool _reserveMode(_Mode mode) => mode.index <= _Mode.reserveNormal.index;
bool _beforeMode(_Mode mode) => mode == _Mode.reserveBefore || mode == _Mode.claimBefore;
bool _afterMode(_Mode mode) => mode == _Mode.reserveAfter || mode == _Mode.claimAfter;

void _verifyNative() {
  final expected = _verifyBundle();
  final db = sql.sqlite3.openInMemory();
  try {
    _verifyLoadedNative(expected);
    _quietNative(db);
  } finally {
    db.close();
  }
}

String _hex(Uint8List data) => data.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void _requirePrivateDirectory(Directory directory) {
  _require(FileSystemEntity.typeSync(directory.path, followLinks: false) ==
      FileSystemEntityType.directory);
  final temp = Directory.systemTemp.resolveSymbolicLinksSync();
  final canonical = directory.resolveSymbolicLinksSync();
  _require(canonical == directory.path && directory.parent.path == temp &&
      directory.uri.pathSegments.where((s) => s.isNotEmpty).last.startsWith('eduverse-journal-probe-'));
  _require((directory.statSync().mode & 0x3f) == 0);
}

void _requireFixture(File file) {
  _requirePrivateDirectory(file.parent);
  _require(file.path == file.parent.path + '/journal.db' &&
      FileSystemEntity.typeSync(file.path, followLinks: false) == FileSystemEntityType.file &&
      file.resolveSymbolicLinksSync() == file.path && (file.statSync().mode & 0x3f) == 0);
}

sql.Database _openExisting(File file, Uint8List key) {
  _requireFixture(file);
  final db = sql.sqlite3.open(file.path, mode: sql.OpenMode.readWrite);
  try {
    _key(db, key);
    // Parent established DELETE. Do not change journal mode during contention.
    _require(_scalar(db, 'PRAGMA journal_mode') == 'delete');
    db.execute('PRAGMA synchronous = EXTRA');
    _require(_scalar(db, 'PRAGMA synchronous') == 3);
    db.execute('PRAGMA busy_timeout = 0');
    return db;
  } catch (_) {
    db.close();
    rethrow;
  }
}

void _initialize(File file, Uint8List key) {
  _requirePrivateDirectory(file.parent);
  _require(!file.existsSync());
  final db = sql.sqlite3.open(file.path);
  try {
    _key(db, key);
    _journalSettings(db);
    db.execute('''
      CREATE TABLE journal(
        scope_tag TEXT NOT NULL, operation_tag TEXT NOT NULL, payload_tag TEXT NOT NULL,
        revision INTEGER NOT NULL, phase TEXT NOT NULL, reservation_tag TEXT,
        PRIMARY KEY(scope_tag,operation_tag),
        CHECK ((phase='prepared' AND revision=0 AND reservation_tag IS NULL)
          OR (phase='reserved' AND revision=1 AND reservation_tag IS NOT NULL)
          OR (phase='claimed' AND revision=2 AND reservation_tag IS NOT NULL))
      ) STRICT
    ''');
    db.execute('INSERT INTO journal VALUES (?,?,?,0,?,NULL)', [_scope,_operation,_payload,'prepared']);
    db.execute('INSERT INTO journal VALUES (?,?,?,0,?,NULL)', [_peer,_operation,_peerPayload,'prepared']);
    _integrity(db);
  } finally {
    db.close();
  }
  _requireFixture(file);
}

void _state(sql.Database db, String phase, int revision, String? reservation) {
  final rows = db.select('SELECT * FROM journal ORDER BY scope_tag,operation_tag');
  _require(rows.length == 2);
  final own = rows.where((r) => r['scope_tag'] == _scope).single;
  final peer = rows.where((r) => r['scope_tag'] == _peer).single;
  _require(own['operation_tag'] == _operation && own['payload_tag'] == _payload &&
      own['phase'] == phase && own['revision'] == revision &&
      own['reservation_tag'] == reservation);
  _require(peer['operation_tag'] == _operation && peer['payload_tag'] == _peerPayload &&
      peer['phase'] == 'prepared' && peer['revision'] == 0 && peer['reservation_tag'] == null);
}

void _verifyState(File file, Uint8List key, String phase, int revision, String? reservation) {
  final db = _openExisting(file,key);
  try {
    _state(db,phase,revision,reservation);
    _integrity(db);
  } finally {
    db.close();
  }
}

// Fixed version + mode + path length + key + reservation bytes + UTF8 private
// fixture path. Anonymous stdin only. No frame data is emitted or persisted.
final class _Frame {
  _Frame(this.mode,this.key,this.reservation,this.file);
  final _Mode mode;
  final Uint8List key;
  final Uint8List reservation;
  final File file;

  static Future<_Frame> read({bool initialize = false}) async {
    final data = <int>[];
    final input = StreamIterator<List<int>>(stdin);
    final elapsed = Stopwatch()..start();
    try {
      try {
        while (true) {
          final remaining = _timeout - elapsed.elapsed;
          _require(remaining > Duration.zero);
          if (!await input.moveNext().timeout(remaining)) break;
          final chunk = input.current;
          _require(data.length + chunk.length <= 1076);
          data.addAll(chunk);
        }
      } finally {
        await input.cancel();
      }
      _require(data.length >= 53 && data[0] == 1 && data[1] < _Mode.values.length);
      final length = data[2] * 256 + data[3];
      _require(length > 0 && length <= 1024 && data.length == 52 + length);
      final file = File(utf8.decode(data.sublist(52),allowMalformed:false));
      if (initialize) {
        _requirePrivateDirectory(file.parent);
        _require(file.path == file.parent.path + '/journal.db' &&
            FileSystemEntity.typeSync(file.path,followLinks:false) ==
                FileSystemEntityType.notFound);
      } else {
        _requireFixture(file);
      }
      Uint8List? key, reservation;
      try {
        final keyBytes = key = Uint8List(32);
        final reservationBytes = reservation = Uint8List(16);
        keyBytes.setRange(0, 32, data, 4);
        reservationBytes.setRange(0, 16, data, 36);
        return _Frame(_Mode.values[data[1]],keyBytes,reservationBytes,file);
      } catch (_) {
        if (key != null) key.fillRange(0,key.length,0);
        if (reservation != null) reservation.fillRange(0,reservation.length,0);
        rethrow;
      }
    } finally {
      data.fillRange(0,data.length,0);
    }
  }
}

Future<void> _emit(String event) async {
  stdout.writeln(event);
  await stdout.flush();
}

void _journalWitness(File file) {
  final journal = File(file.path + '-journal');
  _require(FileSystemEntity.typeSync(journal.path,followLinks:false) == FileSystemEntityType.file);
  _require(journal.lengthSync() > 0 && journal.lengthSync() <= 12000000);
  // Real rollback journal witness only, not hot-journal/power-loss proof.
}

Future<void> _worker() async {
  _verifyNative();
  final frame = await _Frame.read();
  sql.Database? db;
  try {
    db = _openExisting(frame.file,frame.key);
    final reservation = _hex(frame.reservation);
    final reserve = _reserveMode(frame.mode);
    try {
      db.execute('BEGIN IMMEDIATE');
    } on sql.SqliteException catch (error) {
      _require(frame.mode == _Mode.claimNormal && error.resultCode == 5);
      await _emit('BUSY');
      return;
    }
    var transactionEnded = false;
    try {
      if (reserve) {
        db.execute('''
          UPDATE journal SET phase='reserved',revision=1,reservation_tag=?
          WHERE scope_tag=? AND operation_tag=? AND payload_tag=?
            AND phase='prepared' AND revision=0 AND reservation_tag IS NULL
        ''',[reservation,_scope,_operation,_payload]);
      } else {
        db.execute('''
          UPDATE journal SET phase='claimed',revision=2
          WHERE scope_tag=? AND operation_tag=? AND payload_tag=?
            AND phase='reserved' AND revision=1 AND reservation_tag=?
        ''',[_scope,_operation,_payload,reservation]);
      }
      if (db.updatedRows != 1) {
        db.execute('ROLLBACK');
        transactionEnded = true;
        await _emit('REJECTED');
        return;
      }
      _journalWitness(frame.file);
      if (_beforeMode(frame.mode)) {
        await _emit('PRECOMMIT');
        // Parent must kill. Timeout fails closed; no implicit commit.
        await Future<void>.delayed(_timeout);
        throw StateError('Expected synthetic process termination');
      }
      if (frame.mode == _Mode.claimHold) {
        // Subscribe before emitting PRECOMMIT. Parent releases using SIGUSR1
        // only after another real worker observes SQLITE_BUSY.
        final released = Completer<void>();
        final subscription = ProcessSignal.sigusr1.watch().listen((_) {
          if (!released.isCompleted) released.complete();
        });
        try {
          await _emit('PRECOMMIT');
          await released.future.timeout(_timeout);
        } finally {
          await subscription.cancel();
        }
      }
      db.execute('COMMIT');
      transactionEnded = true;
      _state(db,reserve ? 'reserved' : 'claimed',reserve ? 1 : 2,reservation);
      if (_afterMode(frame.mode)) {
        await _emit('COMMITTED_NO_ACK');
        await Future<void>.delayed(_timeout);
        throw StateError('Expected synthetic process termination');
      }
      await _emit(reserve ? 'ACK_RESERVE' : 'ACK_CLAIM');
    } finally {
      if (!transactionEnded) db.execute('ROLLBACK');
    }
  } finally {
    try {
      db?.close();
    } finally {
      frame.key.fillRange(0,frame.key.length,0);
      frame.reservation.fillRange(0,frame.reservation.length,0);
    }
  }
}

// This exact AOT process never starts or supervises another process. The
// external Python fixture owns all worker lifetimes and verifies strict exit
// status, EOF and direct wait/reap. Keys still enter only through stdin.
Future<void> _oneShot(String command) async {
  _verifyNative();
  final initialize = command == '--initialize';
  final frame = await _Frame.read(initialize:initialize);
  try {
    _require(frame.mode == _Mode.reserveNormal);
    switch (command) {
      case '--initialize':
        _initialize(frame.file,frame.key);
        break;
      case '--verify-prepared':
        _verifyState(frame.file,frame.key,'prepared',0,null);
        break;
      case '--verify-reserved':
        _verifyState(frame.file,frame.key,'reserved',1,_hex(frame.reservation));
        break;
      case '--verify-claimed':
        _verifyState(frame.file,frame.key,'claimed',2,_hex(frame.reservation));
        break;
      default:
        throw StateError('Unknown synthetic one-shot command');
    }
    await _emit('ACK_STATE');
  } finally {
    frame.key.fillRange(0,frame.key.length,0);
    frame.reservation.fillRange(0,frame.reservation.length,0);
  }
}

Future<void> main(List<String> args) async {
  try {
    _require(args.length == 1);
    if (args.single == '--worker') {
      await _worker();
    } else {
      await _oneShot(args.single);
    }
  } catch (_) {
    await _emit('FAIL');
    exitCode = 1;
  }
}
