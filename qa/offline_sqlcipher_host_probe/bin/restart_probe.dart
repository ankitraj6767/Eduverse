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
      executable.uri.pathSegments.last == 'restart_probe');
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
  // Dart 3.14 Linux CLI builds use a pinned SDK launcher in bin/restart_probe and
  // a freshly compiled ELF AOT snapshot in lib/libdartaotrestart_probe.so. The sole
  // *other* file must be the exact independently attested native cipher.
  final snapshot = File('${lib.path}/libdartaotrestart_probe.so');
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



const _timeout = Duration(seconds: 20);
const _payload = 'synthetic-restart-draft-opaque';
const _peerPayload = 'synthetic-peer-draft-opaque';
const _operation = 'synthetic-restart-op';
const _issuedTick = 10;
const _expiresTick = 100;
const _scope = ['actor-a','device-a','school-a','year-a','class-a','2030-01-01'];
const _peerScope = ['actor-b','device-b','school-b','year-b','class-b','2030-01-01'];
const _boot = 'synthetic-boot-a';
String _digest(String value) => sha256.convert(utf8.encode(value)).toString();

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

void _privatePath(File file, {required bool create}) {
  final directory = file.parent;
  _require(FileSystemEntity.typeSync(directory.path,followLinks:false) ==
      FileSystemEntityType.directory);
  _require(directory.resolveSymbolicLinksSync() == directory.path &&
      directory.parent.path == Directory.systemTemp.resolveSymbolicLinksSync() &&
      directory.uri.pathSegments.where((s)=>s.isNotEmpty).last.startsWith('eduverse-restart-') &&
      (directory.statSync().mode & 0x3f) == 0);
  _require(file.path == directory.path + '/restart.db');
  final type = FileSystemEntity.typeSync(file.path,followLinks:false);
  if (create) {
    _require(type == FileSystemEntityType.notFound);
  } else {
    _require(type == FileSystemEntityType.file &&
        file.resolveSymbolicLinksSync() == file.path &&
        (file.statSync().mode & 0x3f) == 0);
  }
}

// Every frame contains only a synthetic context choice and an ephemeral
// fixture key. Caller assertions are NOT a device/auth/clock/lineage proof.
// v1, auth, lineage, boot choice, scope variation, path length, tick,
// 32 key bytes, and canonical private UTF-8 path.
final class _Frame {
  _Frame(this.auth,this.lineage,this.boot,this.scope,this.tick,this.key,this.file);
  final bool auth,lineage;
  final String boot;
  final List<String> scope;
  final int tick;
  final Uint8List key;
  final File file;

  bool get eligible => auth && lineage && tick >= _issuedTick && tick < _expiresTick;
  bool get exact => eligible && boot == _boot &&
      List.generate(_scope.length,(i)=>scope[i] == _scope[i]).every((v)=>v);

  static Future<_Frame> read({required bool create}) async {
    final data = <int>[];
    final input = StreamIterator<List<int>>(stdin);
    final elapsed = Stopwatch()..start();
    try {
      try {
        while (true) {
          final remaining = _timeout - elapsed.elapsed;
          _require(remaining > Duration.zero);
          if (!await input.moveNext().timeout(remaining)) break;
          _require(data.length + input.current.length <= 1067);
          data.addAll(input.current);
        }
      } finally {
        await input.cancel();
      }
      _require(data.length >= 44 && data[0] == 1 &&
          data[1] <= 1 && data[2] <= 1 && data[3] <= 1 && data[4] <= 6);
      final size = data[5] * 256 + data[6];
      _require(size > 0 && size <= 1024 && data.length == 43 + size);
      final tick = data[7] * 16777216 + data[8] * 65536 + data[9] * 256 + data[10];
      final file = File(utf8.decode(data.sublist(43),allowMalformed:false));
      _privatePath(file,create:create);
      final scope = List<String>.from(_scope);
      if (data[4] > 0) scope[data[4]-1] = _peerScope[data[4]-1];
      if (data[4] == 6) scope[5] = '2030-01-02';
      final key = Uint8List(32);
      try {
        key.setRange(0,32,data,11);
        return _Frame(data[1] == 1,data[2] == 1,
            data[3] == 0 ? _boot : 'synthetic-boot-b',scope,tick,key,file);
      } catch (_) {
        key.fillRange(0,key.length,0);
        rethrow;
      }
    } finally {
      data.fillRange(0,data.length,0);
    }
  }
}

void _create(_Frame frame) {
  _require(frame.exact);
  final db = sql.sqlite3.open(frame.file.path);
  try {
    _key(db,frame.key);
    _journalSettings(db);
    db.execute("""
      CREATE TABLE draft(
        slot INTEGER PRIMARY KEY CHECK(slot IN (1,2)),
        actor TEXT NOT NULL, device TEXT NOT NULL, school TEXT NOT NULL,
        year TEXT NOT NULL, class_tag TEXT NOT NULL, day TEXT NOT NULL,
        boot TEXT NOT NULL, issued INTEGER NOT NULL, expires INTEGER NOT NULL,
        operation TEXT NOT NULL, payload_digest TEXT NOT NULL,
        phase TEXT NOT NULL, revision INTEGER NOT NULL, payload TEXT,
        CHECK((phase='prepared' AND revision=0 AND payload IS NOT NULL)
           OR (phase='reserved' AND revision=1)
           OR (phase='claimed' AND revision=2))
      ) STRICT
    """);
    db.execute('INSERT INTO draft VALUES (1,?,?,?,?,?,?,?,?,?,?,?,\'prepared\',0,?)',
        [..._scope,_boot,_issuedTick,_expiresTick,_operation,_digest(_payload),_payload]);
    db.execute('INSERT INTO draft VALUES (2,?,?,?,?,?,?,?,?,?,?,?,\'prepared\',0,?)',
        [..._peerScope,_boot,_issuedTick,_expiresTick,'synthetic-peer-op',
          _digest(_peerPayload),_peerPayload]);
    _peer(db);
    _integrity(db);
  } finally {
    db.close();
  }
  _privatePath(frame.file,create:false);
}

const _predicate = 'slot=1 AND actor=? AND device=? AND school=? AND year=? AND class_tag=? AND day=? AND boot=? AND issued<=? AND expires>? AND operation=?';
List<Object> _selectors(_Frame f) => [...f.scope,f.boot,f.tick,f.tick,_operation];

void _peer(sql.Database db) {
  final rows = db.select('SELECT * FROM draft WHERE slot=2');
  _require(rows.length == 1);
  final row = rows.single;
  for (var i=0;i<_peerScope.length;i++) {
    _require(row[['actor','device','school','year','class_tag','day'][i]] == _peerScope[i]);
  }
  _require(row['boot'] == _boot && row['issued'] == _issuedTick &&
      row['expires'] == _expiresTick && row['operation'] == 'synthetic-peer-op' &&
      row['phase'] == 'prepared' && row['revision'] == 0 &&
      row['payload'] == _peerPayload && row['payload_digest'] == _digest(_peerPayload));
}

sql.Row? _metadata(sql.Database db,_Frame frame) {
  final rows = db.select('SELECT phase,revision,payload_digest,payload IS NULL AS purged FROM draft WHERE $_predicate',_selectors(frame));
  if (rows.isEmpty) return null;
  _require(rows.length == 1);
  final row = rows.single;
  _require(row['payload_digest'] == _digest(_payload));
  _require((row['phase'] == 'prepared' && row['revision'] == 0 && row['purged'] == 0) ||
      (row['phase'] == 'reserved' && row['revision'] == 1) ||
      (row['phase'] == 'claimed' && row['revision'] == 2));
  return row;
}

String _read(_Frame frame,{required bool observeTombstone}) {
  if (!frame.eligible) return 'DENIED';
  final db = sql.sqlite3.open(frame.file.path,mode:sql.OpenMode.readOnly);
  try {
    try {
      _key(db,frame.key);
    } on sql.SqliteException catch(error) {
      if (error.resultCode == 26 || error.resultCode == 11) return 'DENIED';
      rethrow;
    }
    final row = _metadata(db,frame);
    if (row == null) return 'DENIED';
    _integrity(db);
    if (row['phase'] == 'prepared') {
      // Only this exact authorized PREPARED path reads the opaque dummy payload.
      final payload = db.select('SELECT payload FROM draft WHERE $_predicate AND phase=\'prepared\' AND revision=0',_selectors(frame));
      _require(payload.length == 1 && payload.single['payload'] == _payload &&
          _digest(payload.single['payload'] as String) == row['payload_digest']);
      return 'PREPARED_AVAILABLE';
    }
    // The reopened coordinator exposes only fixed verification status, never
    // payload or an acknowledgement/dispatch right, even when unpurged.
    return observeTombstone && row['purged'] == 1 ? 'TOMBSTONE' : 'VERIFY_ONLY';
  } finally {
    db.close();
  }
}

// Test-fixture setup only. Not a sync API or an authority reconstructed from
// disk. Fresh one-shot read commands can never call this writer implicitly.
String _fixtureTransition(_Frame frame,String command) {
  _require(frame.exact);
  final db = sql.sqlite3.open(frame.file.path,mode:sql.OpenMode.readWrite);
  var ended = false;
  try {
    _key(db,frame.key);
    _journalSettings(db);
    db.execute('BEGIN IMMEDIATE');
    try {
      switch(command) {
        case '--fixture-reserve':
          db.execute("UPDATE draft SET phase='reserved',revision=1 WHERE $_predicate AND phase='prepared' AND revision=0 AND payload IS NOT NULL",_selectors(frame));
          break;
        case '--fixture-claim':
          db.execute("UPDATE draft SET phase='claimed',revision=2 WHERE $_predicate AND phase='reserved' AND revision=1 AND payload IS NOT NULL",_selectors(frame));
          break;
        case '--fixture-purge':
          db.execute("UPDATE draft SET payload=NULL WHERE $_predicate AND phase IN ('reserved','claimed') AND payload IS NOT NULL",_selectors(frame));
          break;
        default:
          throw StateError('Unknown fixture writer');
      }
      final changed = db.updatedRows;
      _require(changed == 0 || changed == 1);
      if (changed == 0) {
        db.execute('ROLLBACK');
        ended = true;
        _peer(db);
        _integrity(db);
        return 'REJECTED';
      }
      db.execute('COMMIT');
      ended = true;
      final row = _metadata(db,frame) ?? (throw StateError('Missing fixture row'));
      if (command == '--fixture-reserve') _require(row['phase'] == 'reserved' && row['revision'] == 1);
      if (command == '--fixture-claim') _require(row['phase'] == 'claimed' && row['revision'] == 2);
      if (command == '--fixture-purge') _require(row['purged'] == 1 && row['phase'] != 'prepared');
      _peer(db);
      _integrity(db);
      return 'FIXTURE_CHANGED';
    } finally {
      if (!ended) db.execute('ROLLBACK');
    }
  } finally {
    db.close();
  }
}

Future<void> main(List<String> args) async {
  _Frame? frame;
  try {
    _require(args.length == 1);
    final command = args.single;
    _require(const {'--prepare','--read','--fixture-reserve','--fixture-claim',
        '--fixture-purge','--fixture-observe'}.contains(command));
    _verifyNative();
    frame = await _Frame.read(create:command == '--prepare');
    final String result;
    if (command == '--prepare') {
      _create(frame);
      result = 'PREPARED_CREATED';
    } else if (command == '--read' || command == '--fixture-observe') {
      result = _read(frame,observeTombstone:command == '--fixture-observe');
    } else {
      result = _fixtureTransition(frame,command);
    }
    stdout.writeln(result);
  } catch (_) {
    stdout.writeln('FAIL');
    exitCode = 1;
  } finally {
    if (frame != null) frame.key.fillRange(0,frame.key.length,0);
  }
}
