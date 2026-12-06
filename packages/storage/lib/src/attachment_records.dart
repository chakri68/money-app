/// Blobs (F8) and what is attached to payments (T19), as `LedgerStore`
/// reads and writes them.
library;

/// A stored blob's row: its content hash, its file's own key (never
/// logged), and what it is.
final class BlobRecord {
  const BlobRecord({
    required this.hash,
    required this.key,
    required this.size,
    required this.mime,
    required this.createdAt,
  });

  /// SHA-256 (hex) of the plaintext.
  final String hash;

  /// The file's key, 64 lowercase hex characters.
  final String key;

  /// Plaintext bytes.
  final int size;
  final String mime;
  final DateTime createdAt;

  @override
  String toString() => 'BlobRecord($hash, $size bytes, $mime)';
}

/// A blob attached to a payment, as its sheet lists it.
final class StoredAttachment {
  const StoredAttachment({
    required this.txnId,
    required this.hash,
    required this.mime,
    required this.size,
    required this.position,
    required this.addedAt,
  });
  final String txnId;
  final String hash;
  final String mime;
  final int size;

  /// Order on the payment, from 0.
  final int position;
  final DateTime addedAt;
}

/// An attachment taken off a payment: what Undo puts back while the blob
/// is still kept ([blobGrace]).
final class RemovedAttachment {
  const RemovedAttachment({required this.txnId, required this.hash, required this.removedAt});
  final String txnId;
  final String hash;
  final DateTime removedAt;
}

/// A blob no live attachment names, and since when (its last removal, or
/// when it was stored if it was never attached).
final class UnusedBlob {
  const UnusedBlob({required this.hash, required this.since});
  final String hash;
  final DateTime since;
}

/// A receipt cannot go on this payment: there is no such transaction, or
/// it is void (deleted, "Not a payment", or replaced by a new one while the
/// receipt waited to be added).
final class PaymentGone implements Exception {
  const PaymentGone(this.txnId);
  final String txnId;
  @override
  String toString() => 'PaymentGone';
}
