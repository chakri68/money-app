import 'package:flutter/services.dart';
import 'package:money_ingestion/money_ingestion.dart';

/// Typed wrapper over the "money/capture" platform channel.
class CaptureApi {
  const CaptureApi();

  static const _ch = MethodChannel('money/capture');

  /// Receipts' bytes (T19): Kotlin takes them on a background task queue.
  static const _receipts = MethodChannel('money/receipts');

  /// Statement files' bytes (F4e): read by Kotlin on a background task
  /// queue, never on the main thread.
  static const _statements = MethodChannel('money/statements');

  Future<CaptureStatus> capabilities() async {
    final m = await _ch.invokeMapMethod<String, Object?>('capabilities');
    return CaptureStatus.fromMap(m ?? const {});
  }

  Future<bool> requestPermissions() async =>
      await _ch.invokeMethod<bool>('requestPermissions') ?? false;

  /// Queues inbox SMS received at or after [since] (Kotlin bounds it to its
  /// maximum history). See `importTracked`.
  Future<HistoryImport> importHistory({required DateTime since}) async {
    final m = await _ch.invokeMapMethod<String, Object?>(
        'importHistory', {'since': since.millisecondsSinceEpoch});
    return HistoryImport(
      scanned: m?['scanned'] as int? ?? 0,
      candidates: m?['candidates'] as int? ?? 0,
      added: m?['added'] as int? ?? 0,
    );
  }

  Future<void> scheduleProcessing() => _ch.invokeMethod('scheduleProcessing');

  Future<List<PendingEvent>> pending({int limit = 50}) async {
    final l = await _ch.invokeListMethod<Map>('pending', {'limit': limit});
    return [for (final m in l ?? const <Map>[]) PendingEvent.fromMap(m)];
  }

  Future<void> complete(int id, {required String status, required String resultJson}) =>
      _ch.invokeMethod('complete', {'id': id, 'status': status, 'result': resultJson});

  Future<List<ProcessedEvent>> processed({int limit = 200}) async {
    final l = await _ch.invokeListMethod<Map>('processed', {'limit': limit});
    return [for (final m in l ?? const <Map>[]) ProcessedEvent.fromMap(m)];
  }

  // --- Notifications (only through NudgeCenter, via CaptureNotifier) -----

  /// Shows one notification (`ShownNudge.toMap`). Capture flavor only.
  Future<void> nudgePost(Map<String, Object?> nudge) => _ch.invokeMethod('nudgePost', nudge);

  /// Removes a notification (`NudgeCenter.cancel`). Capture flavor only.
  Future<void> nudgeCancel(int id) => _ch.invokeMethod('nudgeCancel', {'id': id});

  /// The ids of the app's notifications on screen now (Kotlin
  /// `Notifier.active`); null when it cannot tell.
  Future<Set<int>?> nudgeActive() async =>
      (await _ch.invokeMethod<List<Object?>>('nudgeActive'))?.whereType<int>().toSet();

  /// Redraws the home-screen widget from its saved figure (T5); a no-op
  /// when none is placed. The core build answers UNSUPPORTED.
  Future<void> widgetRefresh() => _ch.invokeMethod('widgetRefresh');

  /// The notification permission dialog (UI engine only); true when allowed after it.
  Future<bool> requestNotifications() async => await _ch.invokeMethod<bool>('requestNotifications') ?? false;

  /// Opens the app's notification settings (UI engine only).
  Future<void> openNotificationSettings() => _ch.invokeMethod('openNotificationSettings');

  Future<void> backgroundDone() => _ch.invokeMethod('backgroundDone');

  // --- Rules and events -------------------------------------------------

  Future<List<String>> rules() async =>
      await _ch.invokeListMethod<String>('rules') ?? const [];

  Future<void> saveRule(String id, String json) =>
      _ch.invokeMethod('saveRule', {'id': id, 'json': json});

  Future<void> deleteRule(String id) => _ch.invokeMethod('deleteRule', {'id': id});

  Future<List<StoredEvent>> events({int limit = 5000}) async {
    final l = await _ch.invokeListMethod<Map>('events', {'limit': limit});
    return [for (final m in l ?? const <Map>[]) StoredEvent.fromMap(m)];
  }

  /// The stored messages with these queue ids (at most 100), any status: the
  /// messages linked to one transaction, for its detail sheet. Missing ids
  /// are left out.
  Future<List<QueuedMessage>> messages(List<int> ids) async {
    if (ids.isEmpty) return const [];
    final l = await _ch.invokeListMethod<Map>('messages', {'ids': ids});
    return [for (final m in l ?? const <Map>[]) QueuedMessage.fromMap(m)];
  }

  // --- Ledger -----------------------------------------------------------

  /// The ledger database key: 32 random bytes made once on this device and
  /// kept wrapped by the Android Keystore, as 64 lowercase hex characters.
  /// Capture flavor only (the core build answers UNSUPPORTED).
  Future<String> ledgerKey() async {
    final k = await _ch.invokeMethod<String>('ledgerKey');
    if (k == null) throw StateError('no ledger key');
    return k;
  }

  /// Directory of the ledger file: the app documents directory (the one
  /// path_provider names), from Kotlin so the headless engines need no plugin.
  /// Capture flavor only.
  Future<String> ledgerDirectory() async {
    final d = await _ch.invokeMethod<String>('ledgerDirectory');
    if (d == null) throw StateError('no ledger directory');
    return d;
  }

  /// The ledger to open, read at once (a restore switches key and file
  /// together): its key, its file name in [ledgerDirectory], and the file a
  /// restore replaced (deleted after the next good open). Capture flavor only.
  Future<LedgerTarget> ledgerTarget() async => _target(await _ch.invokeMapMethod<String, Object?>('ledgerTarget'));

  static LedgerTarget _target(Map<String, Object?>? m) {
    final key = m?['key'];
    final name = m?['name'];
    if (key is! String || name is! String) throw StateError('no ledger key');
    final previous = m?['previous'];
    final next = m?['next'];
    return LedgerTarget(
      key: key,
      name: name,
      previous: previous is String ? previous : null,
      next: next is String ? next : null,
    );
  }

  // --- Backup and restore (T16) -------------------------------------------

  /// The key a restore writes the ledger file [name] with (made once for
  /// that name, kept wrapped until [ledgerCommit] or [ledgerDiscardNext]).
  /// Refused while another file's key is held, unless it is [replacing]'s
  /// (the attempt this run took over). Never for the current or replaced
  /// file.
  Future<String> ledgerKeyNext(String name, {String? replacing}) async =>
      await _ch.invokeMethod<String>('ledgerKeyNext', {'name': name, 'replacing': replacing}) ??
      (throw StateError('no ledger key'));

  /// Makes the restored file [name] the ledger (its key, its name and the
  /// file it replaces, in one commit). Refused unless [name] holds the
  /// next key and is on disk. Again once done: nothing changes.
  Future<void> ledgerCommit(String name) => _ch.invokeMethod('ledgerCommit', {'name': name});

  /// Drops the next key if it is still [name]'s.
  Future<void> ledgerDiscardNext(String name) => _ch.invokeMethod('ledgerDiscardNext', {'name': name});

  /// Deletes the ledger file [name] (and its journal files, and its key)
  /// unless the pointer names it, current or replaced: decided and done
  /// under the lock every commit takes. Whether it was deleted.
  Future<bool> ledgerDrop(String name) async => await _ch.invokeMethod<bool>('ledgerDrop', {'name': name}) ?? false;

  /// Deletes and forgets the replaced ledger file [name], when it still is
  /// the replaced one and the current file is on disk.
  Future<bool> ledgerDropPrevious(String name) async =>
      await _ch.invokeMethod<bool>('ledgerDropPrevious', {'name': name}) ?? false;

  /// The current ledger file [name] is missing: the pointer goes back to
  /// the file it replaced (with its key) when that one is there. The target
  /// after.
  Future<LedgerTarget> ledgerRevert(String name) async =>
      _target(await _ch.invokeMapMethod<String, Object?>('ledgerRevert', {'name': name}));

  /// A backup passphrase in [slot] (`backup.auto`, `backup.once`,
  /// `restore.once`), wrapped by the Keystore. Never logged.
  Future<void> secretPut(String slot, String value) => _ch.invokeMethod('secretPut', {'slot': slot, 'value': value});
  Future<String?> secretGet(String slot) => _ch.invokeMethod<String>('secretGet', {'slot': slot});
  Future<void> secretDelete(String slot) => _ch.invokeMethod('secretDelete', {'slot': slot});

  /// UI only: Android's file picker to create the backup file [name] (Drive,
  /// a USB stick, Downloads…), kept writable for later backups; null when
  /// cancelled.
  Future<({String uri, String name})?> docCreate(String name) async {
    final m = await _ch.invokeMapMethod<String, Object?>('docCreate', {'name': name});
    if (m == null) return null;
    return (uri: m['uri']! as String, name: m['name']! as String);
  }

  /// UI only: the picker to open backups (one or both of a pair), each
  /// copied into the app's cache; null when cancelled. More than two is
  /// refused (`TOO_MANY`).
  Future<List<({String path, String name, int bytes})>?> docOpen() async {
    final list = await _ch.invokeListMethod<Map>('docOpen');
    if (list == null) return null;
    return [
      for (final m in list)
        (path: m['path']! as String, name: m['name']! as String, bytes: (m['bytes']! as num).toInt()),
    ];
  }

  /// Copies the app file [path] over the picked document [uri] ("wt", else
  /// "w"), then reads it back: the size and SHA-256 (hex) of what the
  /// provider now holds.
  Future<({int bytes, String sha256})> docWrite(String path, String uri) async {
    final m = await _ch.invokeMapMethod<String, Object?>('docWrite', {'path': path, 'uri': uri});
    return (bytes: (m?['bytes'] as num? ?? -1).toInt(), sha256: m?['sha256'] as String? ?? '');
  }

  /// Reserves the capture queue's next [count] ids in one step: the base
  /// (the highest id given so far); new SMS get ids above base + [count].
  Future<int> queueReserveBlock(int count) async =>
      (await _ch.invokeMethod<num>('queueReserveBlock', {'count': count}) ?? (throw StateError('no base'))).toInt();

  /// Up to [limit] queued messages (pending and read) with an id above
  /// [after], oldest id first: {id, source, receivedAt, sentAt, sender,
  /// body, status, result}. Content: never logged.
  Future<List<Map<String, Object?>>> queueExport({required int after, int limit = 1000}) async => [
    for (final m in await _ch.invokeListMethod<Map>('queueExport', {'after': after, 'limit': limit}) ?? const [])
      m.cast<String, Object?>(),
  ];

  /// [text] in Unicode NFC (Kotlin's `java.text.Normalizer`): a passphrase
  /// typed on two keyboards becomes the same bytes.
  Future<String> textNfc(String text) async => await _ch.invokeMethod<String>('textNfc', {'text': text}) ?? text;

  /// Drops the kept permission to write [uri].
  Future<void> docForget(String uri) => _ch.invokeMethod('docForget', {'uri': uri});

  /// Keeps the capture queue's next ids above [atLeast].
  Future<void> queueReserve(int atLeast) => _ch.invokeMethod('queueReserve', {'atLeast': atLeast});

  /// Adds backed-up messages to the queue under their ids (at most 500 per
  /// call); how many were new.
  Future<int> queueRestore(List<Map<String, Object?>> messages) async =>
      await _ch.invokeMethod<int>('queueRestore', {'messages': messages}) ?? 0;

  Future<String> appVersion() async => await _ch.invokeMethod<String>('appVersion') ?? '';

  // --- Local model (LiteRT-LM) -------------------------------------------

  Future<List<LlmModel>> llmModels() async {
    final l = await _ch.invokeListMethod<Map>('llmModels');
    return [for (final m in l ?? const <Map>[]) LlmModel.fromMap(m)];
  }

  Future<void> llmSelect(String name) => _ch.invokeMethod('llmSelect', {'name': name});

  Future<void> llmDelete(String name) => _ch.invokeMethod('llmDelete', {'name': name});

  /// Opens the system file picker; returns the imported model name or null.
  Future<String?> llmImport() => _ch.invokeMethod<String>('llmImport');

  Future<({String raw, int ms})> llmPropose(String system, String message) async {
    final m = await _ch.invokeMapMethod<String, Object?>(
        'llmPropose', {'system': system, 'message': message});
    return (raw: m!['raw']! as String, ms: m['ms']! as int);
  }

  // --- Local-model jobs (survive the UI; see AiJobWorker) ---------------

  /// Returns false when a job is already queued or running (a read waiting
  /// for charging and screen off gives way). [now]: "Read now", a read that
  /// ignores the backlog rules for this run.
  Future<bool> aiJobStart(String kind, {bool now = false}) async =>
      await _ch.invokeMethod<bool>('aiJobStart', {'kind': kind, 'now': now}) ?? false;

  Future<void> aiJobCancel(String kind) => _ch.invokeMethod('aiJobCancel', {'kind': kind});

  Future<AiJobStatus> aiJobStatus() async =>
      AiJobStatus.fromList(await _ch.invokeListMethod<Map>('aiJobStatus') ?? const []);

  /// Inside a job only.
  Future<void> jobProgress(int done, int total) =>
      _ch.invokeMethod('jobProgress', {'done': done, 'total': total});

  /// Stops a running light job a screen may stop (Kotlin `STOPPABLE`:
  /// `statementImport`); it ends after its batch, its progress saved.
  Future<void> jobStop(String kind) => _ch.invokeMethod('jobStop', {'kind': kind});

  /// Inside a job only: true once the user or the system stopped the job.
  Future<bool> jobCancelled() async => await _ch.invokeMethod<bool>('jobCancelled') ?? false;

  /// Whether the screen is on and the phone is on a charger, right now.
  Future<DeviceState> deviceState() async {
    final m = await _ch.invokeMapMethod<String, Object?>('deviceState');
    return DeviceState(screenOn: m?['screenOn'] as bool? ?? true, charging: m?['charging'] as bool? ?? false);
  }

  /// Inside a read job only: when this run ends, queue the read again to wait
  /// for charging and screen off (see AiJobWorker).
  Future<void> jobDefer() => _ch.invokeMethod('jobDefer');

  /// Light jobs (F6: insights, digest, reminders, nudgeFlush; see
  /// `JobScheduler`): runs [kind] at [at] (inexact: WorkManager), or, with
  /// no [at], soon after a short delay (several calls in that delay make one
  /// run). Replaces a pending one; while one runs, queues one after it.
  Future<void> jobSchedule(String kind, {DateTime? at}) =>
      _ch.invokeMethod('jobSchedule', {'kind': kind, 'at': at?.millisecondsSinceEpoch});

  /// Drops a pending light job of [kind] (a running one finishes).
  Future<void> jobUnschedule(String kind) => _ch.invokeMethod('jobUnschedule', {'kind': kind});

  Future<void> aiPut(String key, String json) => _ch.invokeMethod('aiPut', {'key': key, 'json': json});

  Future<void> aiDelete(String key) => _ch.invokeMethod('aiDelete', {'key': key});

  /// Compare-and-set in one SQLite transaction (`KeyValueStore.update`):
  /// writes [json] only if [key] still holds [expected] (null: absent).
  Future<bool> aiUpdate(String key, String? expected, String json) async =>
      await _ch.invokeMethod<bool>('aiUpdate', {'key': key, 'expected': expected, 'json': json}) ?? false;

  Future<Map<String, String>> aiGet(String prefix) async =>
      await _ch.invokeMapMethod<String, String>('aiGet', {'prefix': prefix}) ?? const {};

  // --- Receipts (T19) -----------------------------------------------------

  /// Inside the receipt-reading job only (F2): what Kotlin makes of a
  /// stored receipt's [bytes]. [mode] `auto`: the local model looks at it
  /// (the photo, or a PDF's first pages) when the active model can see
  /// images, answering `raw`; else (and with `text`) on-device text
  /// recognition, answering `text`. `model`: a model is installed. On the
  /// receipts channel (a background task queue: the bytes never cross the
  /// main thread); the model runs on the model thread, one call at a time.
  Future<({String? raw, String? text, bool model})> receiptRead(
    Uint8List bytes,
    String mime, {
    required String mode,
    required String system,
    required String message,
  }) async {
    final m = await _receipts.invokeMapMethod<String, Object?>('receiptRead', {
      'bytes': bytes,
      'mime': mime,
      'mode': mode,
      'system': system,
      'message': message,
    });
    return (raw: m?['raw'] as String?, text: m?['text'] as String?, model: m?['model'] as bool? ?? false);
  }

  /// UI only: picks one receipt from [source] (`camera`, `photos`, `file`):
  /// the uri the import job reads (a content uri, or `camera:<name>` for a
  /// photo just taken into the app's cache) and its type; null when
  /// cancelled. No app for it: `NO_APP`.
  /// UI only: the document picker for a statement (CSV, XLS, XLSX, HTML;
  /// no permission). Null when cancelled. The name is for the screen only.
  Future<({String uri, String? name, int? size})?> statementPick() async {
    final m = await _ch.invokeMapMethod<String, Object?>('statementPick');
    if (m == null) return null;
    final uri = m['uri'];
    if (uri is! String) return null;
    final size = m['size'];
    return (uri: uri, name: m['name'] as String?, size: size is int ? size : null);
  }

  /// A picked statement's bytes (at most 20 MB: `BAD_ARGS` `too large`;
  /// unreadable: `gone`). Read once, never copied to storage.
  ///
  /// [size] (from the pick, when the provider gave it) sizes Kotlin's
  /// buffer once. The uri is like the name: never in a route, KV or a log.
  Future<Uint8List> statementRead(String uri, {int? size}) async =>
      (await _statements.invokeMethod<Uint8List>('statementRead', {'uri': uri, 'size': ?size})) ??
      (throw PlatformException(code: 'BAD_ARGS', message: 'gone'));

  Future<({String uri, String mime})?> receiptPick(String source) async {
    final m = await _ch.invokeMapMethod<String, Object?>('receiptPick', {'source': source});
    if (m == null) return null;
    return (uri: m['uri']! as String, mime: m['mime'] as String? ?? '');
  }

  /// Jobs: the bytes to store for a picked [uri] (a photo downscaled,
  /// upright, JPEG without metadata; a PDF as it is, with its pages).
  /// Refused (`BAD_ARGS`) with the message `gone`, `too large` or
  /// `unsupported`.
  Future<({Uint8List bytes, String mime, int? pages})> receiptPrepare(String uri, String mime) async {
    final m = await _receipts.invokeMapMethod<String, Object?>('receiptPrepare', {'uri': uri, 'mime': mime});
    return (
      bytes: m!['bytes']! as Uint8List,
      mime: m['mime']! as String,
      pages: (m['pages'] as num?)?.toInt(),
    );
  }

  /// The import of [uri] is over: the camera's file goes, the picker's
  /// kept read access is let go.
  Future<void> receiptRelease(String uri) => _ch.invokeMethod('receiptRelease', {'uri': uri});

  /// Deletes cached receipt files no import waits for ([keep]: their uris).
  Future<void> receiptSweep(List<String> keep) => _ch.invokeMethod('receiptSweep', {'keep': keep});

  /// Opens a decrypted PDF for an in-app viewer: its handle and page count
  /// (each open PDF has its own; close it with [receiptPdfClose]).
  Future<({int id, int pages})> receiptPdfOpen(Uint8List bytes) async {
    final m = await _receipts.invokeMapMethod<String, Object?>('receiptPdfOpen', {'bytes': bytes});
    return (id: (m!['id']! as num).toInt(), pages: (m['pages']! as num).toInt());
  }

  /// Page [page] of open PDF [id] drawn about [width] pixels wide, as PNG.
  Future<Uint8List> receiptPdfPage(int id, int page, int width) async =>
      (await _receipts.invokeMethod<Uint8List>('receiptPdfPage', {'id': id, 'page': page, 'width': width}))!;

  Future<void> receiptPdfClose(int id) => _receipts.invokeMethod('receiptPdfClose', {'id': id});

  /// UI only, on the owner's tap: the share sheet for one decrypted
  /// receipt (a cache copy Kotlin keeps a few minutes for the app it goes
  /// to, then deletes).
  Future<void> receiptShare(Uint8List bytes, String mime) =>
      _receipts.invokeMethod('receiptShare', {'bytes': bytes, 'mime': mime});
}

/// The ledger file to open and its key ([CaptureApi.ledgerTarget]).
class LedgerTarget {
  const LedgerTarget({required this.key, required this.name, this.previous, this.next});
  final String key;
  final String name;

  /// The file whose new key a restore holds, if any.
  final String? next;
  final String? previous;
}

/// The phone's state, as a backlog read sees it.
class DeviceState {
  const DeviceState({required this.screenOn, required this.charging});
  final bool screenOn;
  final bool charging;

  /// A backlog read runs only while charging with the screen off.
  bool get allowsBacklog => charging && !screenOn;
}

/// Progress of one background job. [waiting]: a backlog read queued until
/// the phone is charging with the screen off.
class JobProgress {
  final String kind;
  final int done;
  final int total;
  final bool waiting;
  const JobProgress(this.kind, this.done, this.total, {this.waiting = false});

  @override
  bool operator ==(Object other) =>
      other is JobProgress &&
      other.kind == kind &&
      other.done == done &&
      other.total == total &&
      other.waiting == waiting;

  @override
  int get hashCode => Object.hash(kind, done, total, waiting);
}

/// Running or queued background jobs, by kind.
class AiJobStatus {
  final Map<String, JobProgress> jobs;
  const AiJobStatus([this.jobs = const {}]);

  AiJobStatus.fromList(List<Map> l)
      : jobs = {
          for (final m in l)
            m['kind'] as String: JobProgress(
              m['kind'] as String,
              m['done'] as int? ?? 0,
              m['total'] as int? ?? 0,
              waiting: m['waiting'] as bool? ?? false,
            ),
        };

  bool get any => jobs.isNotEmpty;

  /// Queued or running, waiting included.
  bool running(String kind) => jobs.containsKey(kind);

  /// Queued until the phone is charging with the screen off.
  bool waiting(String kind) => jobs[kind]?.waiting ?? false;
  JobProgress? operator [](String kind) => jobs[kind];

  @override
  bool operator ==(Object other) =>
      other is AiJobStatus &&
      other.jobs.length == jobs.length &&
      jobs.entries.every((e) => other.jobs[e.key] == e.value);

  @override
  int get hashCode => Object.hashAllUnordered(jobs.values);
}

/// When the sender sent the message; rows queued before it was exposed fall
/// back to [receivedAt].
DateTime _sentAt(Map m) => DateTime.fromMillisecondsSinceEpoch((m['sentAt'] ?? m['receivedAt']) as int);

SourceMessage _sms(int id, String sender, DateTime sentAt, DateTime receivedAt, String body) =>
    SourceMessage.sms(eventId: id, sender: sender, sentAt: sentAt, receivedAt: receivedAt, body: body);

class StoredEvent {
  final int id;
  final String source;
  final DateTime receivedAt;
  final DateTime sentAt;
  final String sender;
  final String body;
  final String resultJson;

  StoredEvent.fromMap(Map m)
      : id = m['id'] as int,
        source = m['source'] as String,
        receivedAt = DateTime.fromMillisecondsSinceEpoch(m['receivedAt'] as int),
        sentAt = _sentAt(m),
        sender = m['sender'] as String,
        body = m['body'] as String,
        resultJson = m['result'] as String;

  SourceMessage get message => _sms(id, sender, sentAt, receivedAt, body);
}

/// A stored message's text and when and from whom it came.
class QueuedMessage {
  final int id;
  final DateTime sentAt;
  final String sender;
  final String body;

  /// How it was captured (`sms-live`: as it arrived; `sms-history`: an
  /// import), and when it was queued; null when not told.
  final String? source;
  final DateTime? receivedAt;

  const QueuedMessage({
    required this.id,
    required this.sentAt,
    required this.sender,
    required this.body,
    this.source,
    this.receivedAt,
  });

  QueuedMessage.fromMap(Map m)
      : id = m['id'] as int,
        sentAt = _sentAt(m),
        sender = m['sender'] as String,
        body = m['body'] as String,
        source = m['source'] as String?,
        receivedAt = switch (m['receivedAt']) {
          final int t => DateTime.fromMillisecondsSinceEpoch(t),
          _ => null,
        };
}

class LlmModel {
  final String name;
  final int bytes;
  final bool active;
  final bool loaded;

  LlmModel.fromMap(Map m)
      : name = m['name'] as String,
        bytes = m['bytes'] as int,
        active = m['active'] as bool,
        loaded = m['loaded'] as bool;
}

class CaptureStatus {
  final bool supported;
  final bool smsGranted;
  final bool notificationsGranted;
  final int pending;
  final int processed;

  const CaptureStatus({
    required this.supported,
    this.smsGranted = false,
    this.notificationsGranted = false,
    this.pending = 0,
    this.processed = 0,
  });

  factory CaptureStatus.fromMap(Map<String, Object?> m) => CaptureStatus(
        supported: m['supported'] as bool? ?? false,
        smsGranted: m['smsGranted'] as bool? ?? false,
        notificationsGranted: m['notificationsGranted'] as bool? ?? false,
        pending: m['pending'] as int? ?? 0,
        processed: m['processed'] as int? ?? 0,
      );
}

class HistoryImport {
  final int scanned, candidates, added;
  const HistoryImport({required this.scanned, required this.candidates, required this.added});
}

class PendingEvent {
  final int id;
  final String source;
  final DateTime receivedAt;
  final DateTime sentAt;
  final String sender;
  final String body;

  PendingEvent.fromMap(Map m)
      : id = m['id'] as int,
        source = m['source'] as String,
        receivedAt = DateTime.fromMillisecondsSinceEpoch(m['receivedAt'] as int),
        sentAt = _sentAt(m),
        sender = m['sender'] as String,
        body = m['body'] as String;

  SourceMessage get message => _sms(id, sender, sentAt, receivedAt, body);
}

class ProcessedEvent {
  final int id;
  final DateTime receivedAt;
  final String resultJson;

  ProcessedEvent.fromMap(Map m)
      : id = m['id'] as int,
        receivedAt = DateTime.fromMillisecondsSinceEpoch(m['receivedAt'] as int),
        resultJson = m['result'] as String;
}
