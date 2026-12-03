/// People as the ledger stores them (foundation F7, ADR-005): someone the
/// user splits payments with, remembered by name, and by phone and UPI ids
/// when known. `LedgerStore`'s people section is the one way to read and
/// write them.
library;

/// How a name is compared: trimmed, inner spaces collapsed, lower case.
/// "Asha", " asha " and "ASHA" are one person.
String personKey(String name) => cleanPersonName(name).toLowerCase();

/// [name] as stored: trimmed, inner spaces collapsed.
String cleanPersonName(String name) => name.trim().replaceAll(RegExp(r'\s+'), ' ');

/// Someone the user splits payments with.
final class Person {
  const Person({required this.id, required this.name, this.phone, this.vpas = const {}});
  final int id;

  /// As first entered (trimmed), or as renamed.
  final String name;

  /// E.164 (`normalisePhone`), if known: at most one person per number.
  final String? phone;

  /// Their UPI ids (`normaliseVpa`): each belongs to one person.
  final Set<String> vpas;

  @override
  bool operator ==(Object o) =>
      o is Person &&
      o.id == id &&
      o.name == name &&
      o.phone == phone &&
      o.vpas.length == vpas.length &&
      o.vpas.containsAll(vpas);
  @override
  int get hashCode => Object.hash(id, name, phone, Object.hashAllUnordered(vpas));
  @override
  String toString() => 'Person($id, $name)';
}

/// What a [PersonConflict] is about.
enum PersonConflictKind {
  /// Someone else has that name (rename).
  nameTaken,

  /// Someone else has that number (phone).
  numberTaken,

  /// A merge where one of two parts of a split is settled and the other
  /// open. No longer raised since schema 9 (T14: the parts are added up,
  /// paid amounts too); kept so older callers still compile.
  splitsDiffer,
}

/// A people write that would break what the ledger keeps true ([kind]); for
/// [PersonConflictKind.splitsDiffer], [txnIds] are those splits'
/// transactions, to settle or reopen one part first. Nothing was changed.
final class PersonConflict implements Exception {
  const PersonConflict(this.kind, {this.txnIds = const []});
  final PersonConflictKind kind;
  final List<String> txnIds;
  @override
  String toString() => 'PersonConflict(${kind.name})';
}
