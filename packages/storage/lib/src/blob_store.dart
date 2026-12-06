/// Encrypted files referenced from ledger rows (foundation F8): receipt
/// photos and PDFs today. Each distinct content is one file in the blob
/// directory, encrypted with its own random 32-byte key; the key is kept
/// only in the ledger's `blob_files` row, so the ledger's own key wraps it
/// (the ledger is encrypted). Content-addressed: a file is named after the
/// SHA-256 of its plaintext (and a tag of its key, so two files of the same
/// content made on two phones never meet: [blobFileName]); the same bytes
/// stored twice are one row and one file. Reference-counted by query: a
/// blob that no live `attachments` row names is garbage, deleted by
/// [BlobStore.collect] after a grace period ([blobGrace]), so Undo works.
///
/// No home-made crypto and no new dependency: each file is a one-row
/// SQLite3MultipleCiphers database in the SQLCipher 4 format (AES-256 with
/// an HMAC on every page), keyed raw like the ledger. Pure Dart over
/// `package:sqlite3`; nothing here logs a value, and plaintext is only ever
/// in memory.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:sqlite3/sqlite3.dart';

import 'attachment_records.dart';
import 'ledger_store.dart';

/// How long a blob no payment uses any more is kept (Undo of a removal, of
/// a deleted payment) before [BlobStore.collect] deletes it.
const blobGrace = Duration(days: 7);

/// How long a file no row names is kept before [BlobStore.collect] deletes
/// it: one being written right now (its row comes after it), or one a
/// restore wrote before switching ledgers.
const blobOrphanGrace = Duration(days: 1);

/// The largest blob stored (a PDF is at most 20 MB; a photo is downscaled).
const blobMaxBytes = 24 * 1024 * 1024;

final _hash = RegExp(r'^[0-9a-f]{64}$');
final _mime = RegExp(r'^[a-z]+/[a-z0-9.+-]{1,64}$');
final _fileName = RegExp(r'^[0-9a-f]{64}-[0-9a-f]{16}\.blob$');

/// The blob directory beside the ledger file (the app's private storage).
String blobDirectory(String ledgerDirectory) => '$ledgerDirectory/blobs';

/// SHA-256 (hex) of [bytes]: a blob's content address.
String blobHashOf(List<int> bytes) => sha256.convert(bytes).toString();

/// The file name of the blob [hash] encrypted with [hexKey]:
/// `<hash>-<tag>.blob`, the tag 16 hex characters of a hash of the key (a
/// one-way label, never the key). A name stands for one (content, key)
/// pair, so a restore that finds a file of that name on the phone knows it
/// is the very file it would write.
String blobFileName(String hash, String hexKey) {
  if (!_hash.hasMatch(hash)) throw ArgumentError('bad hash');
  if (!_hash.hasMatch(hexKey)) throw ArgumentError('bad key');
  final tag = sha256.convert(utf8.encode('money-blob-name:$hexKey')).toString().substring(0, 16);
  return '$hash-$tag.blob';
}

/// Whether [name] is a blob file's name ([blobFileName]).
bool isBlobFileName(String name) => _fileName.hasMatch(name);

/// A blob's content could not be read: its file is missing, or does not
/// decrypt to the content its name says (damaged, or not that file).
final class BlobUnreadable implements Exception {
  const BlobUnreadable(this.reason);

  /// What failed (no content).
  final String reason;
  @override
  String toString() => 'BlobUnreadable($reason)';
}

/// Writes [bytes] to a new blob file at [path], encrypted with the raw
/// [hexKey]: written to `<path>.part` first (synced on commit), read back
/// and checked, then renamed over [path], so a crash leaves either nothing
/// at [path] or the whole file. Throws [StateError] without cipher support
/// (never writes plaintext).
void writeBlobFile(String path, String hexKey, Uint8List bytes) {
  if (!_hash.hasMatch(hexKey)) throw ArgumentError('bad key');
  final part = '$path.part';
  _deleteQuietly(part);
  _deleteQuietly('$part-journal');
  final db = sqlite3.open(part);
  var ok = false;
  try {
    _keyed(db, hexKey);
    db.execute('PRAGMA journal_mode = DELETE');
    db.execute('PRAGMA synchronous = FULL');
    db.execute('BEGIN');
    db.execute('CREATE TABLE blob (id INTEGER PRIMARY KEY CHECK (id = 1), bytes BLOB NOT NULL)');
    db.execute('INSERT INTO blob (id, bytes) VALUES (1, ?)', [bytes]);
    db.execute('COMMIT');
    ok = true;
  } finally {
    db.close();
    if (!ok) _deleteQuietly(part);
  }
  try {
    final back = readBlobFile(part, hexKey);
    if (back.length != bytes.length || blobHashOf(back) != blobHashOf(bytes)) {
      throw const BlobUnreadable('read back');
    }
    File(part).renameSync(path);
    // The rename made durable before the row naming the file is written.
    syncDirectory(File(path).parent.path);
  } on Object {
    _deleteQuietly(part);
    rethrow;
  }
}

/// The plaintext of the blob file at [path], encrypted with [hexKey]; with
/// [hash], checked against it. Throws [BlobUnreadable].
Uint8List readBlobFile(String path, String hexKey, {String? hash}) {
  if (!File(path).existsSync()) throw const BlobUnreadable('missing');
  final db = sqlite3.open(path, mode: OpenMode.readOnly);
  try {
    _keyed(db, hexKey);
    final rows = db.select('SELECT bytes FROM blob WHERE id = 1');
    final bytes = rows.isEmpty ? null : rows.first['bytes'];
    if (bytes is! Uint8List) throw const BlobUnreadable('empty');
    if (hash != null && blobHashOf(bytes) != hash) throw const BlobUnreadable('hash');
    return bytes;
  } on SqliteException {
    throw const BlobUnreadable('undecryptable');
  } finally {
    db.close();
  }
}

typedef _OpenC = Int32 Function(Pointer<Uint8>, Int32);
typedef _OpenD = int Function(Pointer<Uint8>, int);
typedef _FdC = Int32 Function(Int32);
typedef _FdD = int Function(int);
typedef _MallocC = Pointer<Uint8> Function(IntPtr);
typedef _MallocD = Pointer<Uint8> Function(int);
typedef _FreeC = Void Function(Pointer<Uint8>);
typedef _FreeD = void Function(Pointer<Uint8>);

/// fsyncs directory [path] (libc `open` + `fsync`), so a rename in it
/// survives a power cut. Linux and Android only; elsewhere, or on any
/// failure, it does nothing and answers false (best effort: the file's own
/// data is synced either way).
bool syncDirectory(String path) {
  if (!(Platform.isLinux || Platform.isAndroid)) return false;
  try {
    final libc = DynamicLibrary.process();
    final open = libc.lookupFunction<_OpenC, _OpenD>('open');
    final fsync = libc.lookupFunction<_FdC, _FdD>('fsync');
    final close = libc.lookupFunction<_FdC, _FdD>('close');
    final malloc = libc.lookupFunction<_MallocC, _MallocD>('malloc');
    final free = libc.lookupFunction<_FreeC, _FreeD>('free');
    final name = utf8.encode(path);
    final c = malloc(name.length + 1);
    if (c == nullptr) return false;
    try {
      c.asTypedList(name.length + 1)
        ..setAll(0, name)
        ..[name.length] = 0;
      final fd = open(c, 0); // O_RDONLY: enough to fsync a directory.
      if (fd < 0) return false;
      try {
        return fsync(fd) == 0;
      } finally {
        close(fd);
      }
    } finally {
      free(c);
    }
  } on Object {
    return false;
  }
}

/// What [BlobStore.collect] did, and when to run it again.
final class BlobSweep {
  const BlobSweep({this.blobs = 0, this.files = 0, this.next});

  /// Blobs dropped (rows and files).
  final int blobs;

  /// Files deleted that no row named (cut writes, leftovers).
  final int files;

  /// When the next unused blob's grace, or a file's orphan grace, ends
  /// (null: none waiting).
  final DateTime? next;
}

/// The blob store of one ledger: [directory] (the app's private storage)
/// and the rows in [ledger]. Writes and the clean-up are short and
/// idempotent, so a job cut off is simply run again.
final class BlobStore {
  BlobStore(this.ledger, this.directory, {DateTime Function()? clock, Random? random})
    : _clock = clock ?? DateTime.now,
      _random = random ?? Random.secure();

  final LedgerStore ledger;
  final String directory;
  final DateTime Function() _clock;
  final Random _random;

  String _path(BlobRecord b) => '$directory/${blobFileName(b.hash, b.key)}';

  /// Stores [bytes] (of type [mime]) and returns its row. The same content
  /// stored before is not written again (a file gone missing is written
  /// again with its row's key). Otherwise the file is written first (a new
  /// key), then the row: a crash in between leaves an orphan file that
  /// [collect] deletes. Another engine storing the same content at the same
  /// moment wins with its row; this run's file is then an orphan.
  Future<BlobRecord> put(Uint8List bytes, {required String mime}) async {
    if (bytes.isEmpty || bytes.length > blobMaxBytes) throw ArgumentError('bad size');
    if (!_mime.hasMatch(mime)) throw ArgumentError('bad mime');
    final hash = blobHashOf(bytes);
    Directory(directory).createSync(recursive: true);
    if (await ledger.blob(hash) case final known?) {
      if (!File(_path(known)).existsSync()) writeBlobFile(_path(known), known.key, bytes);
      return known;
    }
    final key = [for (var i = 0; i < 32; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();
    final fresh = BlobRecord(
      hash: hash,
      key: key,
      size: bytes.length,
      mime: mime,
      createdAt: _clock(),
    );
    writeBlobFile(_path(fresh), key, bytes);
    return ledger.addBlob(fresh);
  }

  /// The content of blob [hash], decrypted in memory on another isolate
  /// and checked against its hash. Throws [BlobUnreadable] (no such blob,
  /// its file gone or damaged).
  Future<Uint8List> read(String hash) async {
    final b = await ledger.blob(hash) ?? (throw const BlobUnreadable('no row'));
    final path = _path(b);
    final key = b.key;
    return Isolate.run(() => readBlobFile(path, key, hash: hash));
  }

  /// Whether blob [hash]'s file is on this phone (a backup made without
  /// receipts restores the rows only).
  Future<bool> has(String hash) async {
    final b = await ledger.blob(hash);
    return b != null && File(_path(b)).existsSync();
  }

  /// The clean-up: blobs no payment has used for [grace] (rows first, in
  /// one transaction that checks again, then their files), then files no
  /// row names that are older than [orphanGrace] (a write cut off, a
  /// dropped row's file, a restore's leftovers). Never touches a blob a
  /// live attachment names. Run it only while no restore runs (the caller
  /// checks).
  Future<BlobSweep> collect({Duration grace = blobGrace, Duration orphanGrace = blobOrphanGrace}) async {
    final now = _clock();
    final dropped = await ledger.dropUnusedBlobs(before: now.subtract(grace));
    for (final b in dropped) {
      _deleteQuietly(_path(b));
    }
    var files = 0;
    DateTime? next;
    final dir = Directory(directory);
    if (dir.existsSync()) {
      final named = {for (final b in await ledger.blobs()) blobFileName(b.hash, b.key)};
      final cutoff = now.subtract(orphanGrace);
      for (final f in dir.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        final ours = isBlobFileName(name) || name.endsWith('.part') || name.endsWith('.part-journal');
        if (!ours || named.contains(name)) continue;
        try {
          final modified = f.lastModifiedSync();
          if (modified.isBefore(cutoff)) {
            f.deleteSync();
            files++;
          } else {
            // Not old enough yet: the run comes back for it.
            final due = modified.add(orphanGrace);
            if (next == null || due.isBefore(next)) next = due;
          }
        } on FileSystemException {
          // Gone meanwhile.
        }
      }
    }
    final waiting = await ledger.unusedBlobs();
    for (final u in waiting) {
      final due = u.since.add(grace);
      if (next == null || due.isBefore(next)) next = due;
    }
    return BlobSweep(blobs: dropped.length, files: files, next: next);
  }
}

void _keyed(Database db, String hexKey) {
  if (db.select('PRAGMA cipher').isEmpty) {
    throw StateError('SQLite without cipher support: refusing to write or read a blob unencrypted');
  }
  db.execute("PRAGMA cipher = 'sqlcipher'");
  db.execute('PRAGMA legacy = 4');
  db.execute('PRAGMA key = "x\'$hexKey\'"');
  // Nothing decrypted spills to a temporary file.
  db.execute('PRAGMA temp_store = MEMORY');
}

void _deleteQuietly(String path) {
  try {
    final f = File(path);
    if (f.existsSync()) f.deleteSync();
  } on FileSystemException {
    // Gone meanwhile.
  }
}
