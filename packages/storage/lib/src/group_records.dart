/// Groups and trips as the ledger stores them (T14): people splitting
/// payments together. The owner is in every group; members are people
/// (foundation F7). Payments in a group are splits (`splits.group_id`), and
/// what members paid or settled outside the ledger are group entries
/// ([EntryKind]).
library;

import 'package:money_domain/money_domain.dart' show SplitMethod;

import 'people_records.dart';
import 'split_records.dart';

/// A stored group.
final class StoredGroup {
  const StoredGroup({
    required this.id,
    required this.name,
    this.startsOn,
    this.endsOn,
    this.archivedAt,
    required this.members,
    required this.createdAt,
  });
  final int id;
  final String name;

  /// Its first and last day (local midnight), when it has dates.
  final DateTime? startsOn;
  final DateTime? endsOn;

  /// When it was archived; null while active.
  final DateTime? archivedAt;
  bool get archived => archivedAt != null;

  /// The people in it besides the owner, in the order they were added.
  final List<Person> members;
  final DateTime createdAt;
}

/// An expense a member paid for a group (not the owner's: never in the
/// ledger): [paidBy] paid [totalMinor] for [title] at [at], split as
/// [yourMinor] (the owner's part) and [shares] (the others' parts, the
/// payer's own included), adding up exactly.
final class ExpenseInput {
  const ExpenseInput({
    required this.title,
    required this.at,
    required this.totalMinor,
    required this.paidBy,
    this.method = SplitMethod.amounts,
    required this.yourMinor,
    this.yourWeight,
    required this.shares,
  });
  final String title;
  final DateTime at;
  final int totalMinor;

  /// A person id (a member of the group).
  final int paidBy;
  final SplitMethod method;
  final int yourMinor;
  final int? yourWeight;
  final List<ShareInput> shares;
}

/// A group write that would break what the ledger keeps true ([kind]);
/// nothing was changed.
final class GroupConflict implements Exception {
  const GroupConflict(this.kind);
  final GroupConflictKind kind;
  @override
  String toString() => 'GroupConflict(${kind.name})';
}

enum GroupConflictKind {
  /// The payment is in another group already.
  inAnotherGroup,

  /// The person has parts or entries in the group (remove those first).
  memberHasEntries,

  /// The group has payments or entries (only an empty group is deleted).
  notEmpty,

  /// The group is archived (unarchive it to add to it).
  archived,

  /// The group has no members to split with.
  noMembers,
}
