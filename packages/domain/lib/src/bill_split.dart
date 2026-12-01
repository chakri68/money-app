/// Weighted bill splitting with per-line GST and bill-level fees/discounts.
///
/// Every amount is in minor units (paise). The engine never invents a
/// balancing line: if the computed bill total differs from the paid total,
/// the difference is reported in [SplitResult.mismatchMinor].
library;

import 'allocation.dart';
import 'money.dart';

enum AdjustmentKind {
  tax,
  serviceCharge,
  deliveryFee,
  packaging,
  platformFee,
  tip,
  discount,
  roundOff,
  other,
}

enum AdjustmentBasis {
  /// In proportion to each participant's pre-tax item subtotal.
  proportional,

  /// Equally among the eligible participants.
  equal,

  /// Entirely to [BillAdjustment.assignedTo].
  assigned,
}

final class BillLine {
  final String id;
  final String description;

  /// Pre-tax line amount (quantity × unit price, after any item-specific
  /// discount). Must be >= 0.
  final int amountMinor;

  /// Tax printed against this line, if the bill shows it per line. Follows
  /// the same participant weights as the line.
  final int taxMinor;

  /// GST rate in basis points (500 = 5%), used to target bill-level tax
  /// totals at the right lines when tax is printed per rate, not per line.
  final int? taxRateBp;

  /// participant id -> weight. Equal sharing = all weights 1.
  final Map<String, int> weights;

  const BillLine({
    required this.id,
    required this.amountMinor,
    required this.weights,
    this.description = '',
    this.taxMinor = 0,
    this.taxRateBp,
  });
}

final class BillAdjustment {
  final AdjustmentKind kind;
  final String label;

  /// Signed: fees/taxes positive, discounts negative.
  final int amountMinor;
  final AdjustmentBasis basis;
  final String? assignedTo;

  /// Restrict to these participants (default: everyone with items, or all
  /// participants if the bill has no lines).
  final List<String>? among;

  /// Only lines with this GST rate form the proportional base. Use for
  /// "CGST 2.5% / SGST 2.5%" totals on a bill with mixed rates.
  final int? onlyTaxRateBp;

  const BillAdjustment({
    required this.kind,
    required this.amountMinor,
    this.label = '',
    this.basis = AdjustmentBasis.proportional,
    this.assignedTo,
    this.among,
    this.onlyTaxRateBp,
  });
}

final class Bill {
  final String currency;

  /// Stable order; also the tie-break order for leftover paise.
  final List<String> participants;
  final List<BillLine> lines;
  final List<BillAdjustment> adjustments;

  const Bill({
    required this.participants,
    this.lines = const [],
    this.adjustments = const [],
    this.currency = 'INR',
  });

  int get totalMinor =>
      lines.fold<int>(0, (a, l) => a + l.amountMinor + l.taxMinor) +
      adjustments.fold<int>(0, (a, x) => a + x.amountMinor);
}

final class ParticipantShare {
  final String participant;
  int itemsMinor = 0;
  int lineTaxMinor = 0;
  final Map<AdjustmentKind, int> adjustmentsMinor = {};

  ParticipantShare(this.participant);

  int get totalMinor =>
      itemsMinor +
      lineTaxMinor +
      adjustmentsMinor.values.fold<int>(0, (a, b) => a + b);
}

final class SplitResult {
  final Map<String, ParticipantShare> shares;
  final int billTotalMinor;

  /// paidTotal - billTotal when a paid total was supplied; 0 means the bill
  /// fully explains the payment. Never silently absorbed.
  final int? mismatchMinor;

  const SplitResult(this.shares, this.billTotalMinor, this.mismatchMinor);

  int shareOf(String p) => shares[p]!.totalMinor;
}

class InvalidBill implements Exception {
  final String message;
  const InvalidBill(this.message);
  @override
  String toString() => 'InvalidBill: $message';
}

SplitResult splitBill(Bill bill, {int? paidTotalMinor}) {
  final ps = bill.participants;
  if (ps.isEmpty) throw const InvalidBill('no participants');
  if (ps.toSet().length != ps.length) {
    throw const InvalidBill('duplicate participant');
  }
  final known = ps.toSet();
  final shares = {for (final p in ps) p: ParticipantShare(p)};

  // Per-participant pre-tax base, overall and per GST rate.
  final base = {for (final p in ps) p: 0};
  final baseByRate = <int, Map<String, int>>{};

  for (final line in bill.lines) {
    checkedMinor(line.amountMinor);
    checkedMinor(line.taxMinor);
    if (line.amountMinor < 0 || line.taxMinor < 0) {
      throw InvalidBill('line ${line.id} has a negative amount');
    }
    if (line.weights.isEmpty) {
      throw InvalidBill('line ${line.id} has no participants');
    }
    for (final p in line.weights.keys) {
      if (!known.contains(p)) {
        throw InvalidBill('line ${line.id}: unknown participant $p');
      }
    }
    // Iterate in bill participant order for deterministic tie-breaks.
    final who = [for (final p in ps) if (line.weights.containsKey(p)) p];
    final w = [for (final p in who) line.weights[p]!];
    final items = allocateLargestRemainder(line.amountMinor, w);
    final tax = allocateLargestRemainder(line.taxMinor, w);
    for (var i = 0; i < who.length; i++) {
      shares[who[i]]!
        ..itemsMinor += items[i]
        ..lineTaxMinor += tax[i];
      base[who[i]] = base[who[i]]! + items[i];
      if (line.taxRateBp != null) {
        final m = baseByRate.putIfAbsent(line.taxRateBp!, () => {});
        m[who[i]] = (m[who[i]] ?? 0) + items[i];
      }
    }
  }

  final withItems = [for (final p in ps) if (base[p]! > 0) p];
  final defaultAmong = withItems.isEmpty ? ps : withItems;

  for (final adj in bill.adjustments) {
    checkedMinor(adj.amountMinor);
    final among = adj.among ?? defaultAmong;
    for (final p in among) {
      if (!known.contains(p)) {
        throw InvalidBill('${adj.label}: unknown participant $p');
      }
    }
    final ordered = [for (final p in ps) if (among.contains(p)) p];
    if (ordered.isEmpty) throw InvalidBill('${adj.label}: nobody to charge');

    void add(String p, int v) {
      final m = shares[p]!.adjustmentsMinor;
      m[adj.kind] = (m[adj.kind] ?? 0) + v;
    }

    switch (adj.basis) {
      case AdjustmentBasis.assigned:
        final to = adj.assignedTo;
        if (to == null || !known.contains(to)) {
          throw InvalidBill('${adj.label}: assigned participant missing');
        }
        add(to, adj.amountMinor);
      case AdjustmentBasis.equal:
        final parts = allocateEqually(adj.amountMinor, ordered.length);
        for (var i = 0; i < ordered.length; i++) {
          add(ordered[i], parts[i]);
        }
      case AdjustmentBasis.proportional:
        final src = adj.onlyTaxRateBp == null
            ? base
            : (baseByRate[adj.onlyTaxRateBp!] ?? const <String, int>{});
        final w = [for (final p in ordered) src[p] ?? 0];
        if (w.every((x) => x == 0)) {
          throw InvalidBill('${adj.label}: no item base to apportion over');
        }
        final parts = allocateLargestRemainder(adj.amountMinor, w);
        for (var i = 0; i < ordered.length; i++) {
          add(ordered[i], parts[i]);
        }
    }
  }

  final total = bill.totalMinor;
  // Invariant: the split explains every paisa of the bill.
  final sum = shares.values.fold<int>(0, (a, s) => a + s.totalMinor);
  if (sum != total) {
    throw StateError('allocation invariant broken: $sum != $total');
  }
  return SplitResult(
    shares,
    total,
    paidTotalMinor == null ? null : paidTotalMinor - total,
  );
}
