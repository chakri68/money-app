/// The column mapping the owner confirms for a statement format: what each
/// column holds, how dates are ordered and how direction is written. Saved
/// as JSON `{"v":1,…}` with the format (plan §3.5).
library;

import 'grid.dart';
import 'values.dart';

/// What a column holds.
enum ColumnRole {
  date,
  valueDate,
  narration,
  reference,
  moneyOut,
  moneyIn,
  amount,
  drCr,
  balance,
  ignore,
}

/// How a row's direction is written.
enum DirectionShape {
  /// Separate money out and money in columns, one filled per row.
  twoColumns,

  /// One amount column and a Dr/Cr column.
  amountWithDrCrColumn,

  /// One amount column with a `Dr`/`Cr` suffix ("1,200.00 Dr").
  amountWithSuffix,

  /// One signed amount column ([StatementMapping.negativeIsOut] says which
  /// sign is money out).
  signed,
}

/// What the balance column counts (C1 of the F4a review). Set by the owner
/// or by the account's type (a card's balance is what is owed), never by
/// the continuity proof: with an owed balance every direction inverted
/// also balances, so continuity cannot tell them apart.
enum BalanceConvention {
  /// Money held (a bank or wallet account): money in raises it.
  held,

  /// Money owed (a credit card): a charge raises it, a payment lowers it.
  owed,
}

/// Labels of printed totals the owner picked once (plan §3.6.2): a cell
/// whose text equals the label (lower-cased, whitespace collapsed) is
/// followed by its value, to the right or in the cell below.
final class TotalsLabels {
  final String? opening, closing, totalOut, totalIn;
  const TotalsLabels({this.opening, this.closing, this.totalOut, this.totalIn});

  bool get isEmpty => opening == null && closing == null && totalOut == null && totalIn == null;

  Map<String, Object?> toJson() => {
        'opening': ?opening,
        'closing': ?closing,
        'out': ?totalOut,
        'in': ?totalIn,
      };

  static TotalsLabels? fromJson(Object? j) {
    if (j is! Map) return null;
    String? s(String k) => j[k] is String ? j[k] as String : null;
    return TotalsLabels(opening: s('opening'), closing: s('closing'), totalOut: s('out'), totalIn: s('in'));
  }

  @override
  bool operator ==(Object o) =>
      o is TotalsLabels && o.opening == opening && o.closing == closing && o.totalOut == totalOut && o.totalIn == totalIn;
  @override
  int get hashCode => Object.hash(opening, closing, totalOut, totalIn);
}

final class StatementMapping {
  /// 2: [balance] required, [directionConfirmed] added (F4a fix waves 2
  /// and 3). No v1 mapping was ever saved.
  static const version = 2;

  /// One role per column, by column index; columns past the end are
  /// [ColumnRole.ignore].
  final List<ColumnRole> roles;
  final DateOrder dateOrder;
  final DirectionShape shape;

  /// For [DirectionShape.signed]: a negative amount is money out (bank
  /// exports) or, when false, money in (card exports listing charges as
  /// positive).
  ///
  /// Only bare signs: an explicit Dr/Cr marker on the amount wins.
  final bool negativeIsOut;

  /// Required, never defaulted: from the account's type or the owner.
  final BalanceConvention balance;

  /// The owner confirmed one row's direction in the preview ("Salary on 1
  /// Nov shows as money in") for exactly this mapping. Saved with the
  /// format; any change to the roles, shape, sign or convention clears it.
  final bool directionConfirmed;

  /// A dated row followed by lines with amounts and an empty date cell (a
  /// merged date cell in a spreadsheet): those lines take the date above.
  /// Off by default; an undated line with amounts is then an issue.
  ///
  /// Applies only when a balance column is mapped: an inherited line must
  /// carry a balance, which continuity then checks. Without one nothing
  /// could tell a merged-date row from a footer ("Grand Sum") whose words
  /// the region does not know, so such lines stay `noDate` issues.
  final bool inheritDate;
  final TotalsLabels? totals;

  const StatementMapping({
    required this.roles,
    this.dateOrder = DateOrder.dayFirst,
    required this.shape,
    this.negativeIsOut = true,
    required this.balance,
    this.directionConfirmed = false,
    this.inheritDate = false,
    this.totals,
  });

  /// Whether directions read with this mapping rest on [balance] alone, so
  /// the import can be checked only after the owner confirms a direction.
  /// [moneyFromHeaders] is never the caller's word: `readRows` derives it
  /// by comparing the money roles with the header's own words
  /// ([StatementTable.moneyFromHeaders]). Money columns the headers do not
  /// name (filled by the proof, or picked by hand) need confirming, and so
  /// does a signed amount when the file has bare signs ([bareSigns]).
  bool needsDirectionConfirm({required bool bareSigns, required bool moneyFromHeaders}) =>
      !directionConfirmed && (!moneyFromHeaders || (shape == DirectionShape.signed && bareSigns));

  /// This mapping with its direction confirmed by the owner.
  ///
  /// Contract (F4f): call it only from the preview action where the owner
  /// was shown at least one row's direction read with exactly this mapping
  /// (same roles, shape, sign and convention: "Salary on 1 Nov shows as
  /// money in") and agreed. It checks nothing itself: it confirms whatever
  /// mapping it is called on. Never call it when a mapping is built or
  /// saved, or on the owner's behalf. Any later change to the roles, shape,
  /// sign or convention clears it ([copyWith]).
  StatementMapping confirmDirection() => copyWith(directionConfirmed: true);

  ColumnRole roleOf(int column) => column < roles.length ? roles[column] : ColumnRole.ignore;

  /// The first column with [role], or null.
  int? columnOf(ColumnRole role) {
    final i = roles.indexOf(role);
    return i < 0 ? null : i;
  }

  List<int> columnsOf(ColumnRole role) => [
        for (var i = 0; i < roles.length; i++)
          if (roles[i] == role) i,
      ];

  /// Whether the roles fit [shape]: exactly one date column; at most one of
  /// each other role except narration; the amount columns [shape] needs.
  bool get isValid {
    int count(ColumnRole r) => roles.where((x) => x == r).length;
    if (count(ColumnRole.date) != 1) return false;
    for (final r in [
      ColumnRole.valueDate,
      ColumnRole.reference,
      ColumnRole.moneyOut,
      ColumnRole.moneyIn,
      ColumnRole.amount,
      ColumnRole.drCr,
      ColumnRole.balance,
    ]) {
      if (count(r) > 1) return false;
    }
    return switch (shape) {
      DirectionShape.twoColumns =>
        count(ColumnRole.moneyOut) == 1 && count(ColumnRole.moneyIn) == 1 && count(ColumnRole.amount) == 0,
      DirectionShape.amountWithDrCrColumn =>
        count(ColumnRole.amount) == 1 && count(ColumnRole.drCr) == 1 && count(ColumnRole.moneyOut) + count(ColumnRole.moneyIn) == 0,
      DirectionShape.amountWithSuffix || DirectionShape.signed =>
        count(ColumnRole.amount) == 1 && count(ColumnRole.moneyOut) + count(ColumnRole.moneyIn) == 0,
    };
  }

  StatementMapping copyWith({
    List<ColumnRole>? roles,
    DateOrder? dateOrder,
    DirectionShape? shape,
    bool? negativeIsOut,
    BalanceConvention? balance,
    bool? directionConfirmed,
    bool? inheritDate,
    TotalsLabels? totals,
    bool clearTotals = false,
  }) {
    final next = StatementMapping(
      roles: roles ?? this.roles,
      dateOrder: dateOrder ?? this.dateOrder,
      shape: shape ?? this.shape,
      negativeIsOut: negativeIsOut ?? this.negativeIsOut,
      balance: balance ?? this.balance,
      inheritDate: inheritDate ?? this.inheritDate,
      totals: clearTotals ? null : (totals ?? this.totals),
    );
    // A confirmation holds only for the mapping that was confirmed.
    final same = _listEq(next.roles, this.roles) &&
        next.shape == this.shape &&
        next.negativeIsOut == this.negativeIsOut &&
        next.balance == this.balance;
    return StatementMapping(
      roles: next.roles,
      dateOrder: next.dateOrder,
      shape: next.shape,
      negativeIsOut: next.negativeIsOut,
      balance: next.balance,
      directionConfirmed: directionConfirmed ?? (same && this.directionConfirmed),
      inheritDate: next.inheritDate,
      totals: next.totals,
    );
  }

  Map<String, Object?> toJson() => {
        'v': version,
        'roles': [for (final r in roles) r.name],
        'dateOrder': dateOrder.name,
        'shape': shape.name,
        'negativeIsOut': negativeIsOut,
        'balance': balance.name,
        'directionConfirmed': directionConfirmed,
        'inheritDate': inheritDate,
        if (totals != null && !totals!.isEmpty) 'totals': totals!.toJson(),
      };

  /// A saved mapping. Throws [StatementException] (`unknownMappingVersion`)
  /// for any other version or a damaged value: a mapping is never guessed.
  factory StatementMapping.fromJson(Map<String, Object?> j) {
    const bad = StatementException(StatementError.unknownMappingVersion);
    if (j['v'] != version) throw bad;
    T byName<T extends Enum>(List<T> values, Object? name) {
      for (final v in values) {
        if (v.name == name) return v;
      }
      throw bad;
    }

    final roles = j['roles'];
    if (roles is! List) throw bad;
    final neg = j['negativeIsOut'];
    final inherit = j['inheritDate'];
    final confirmed = j['directionConfirmed'];
    if (neg is! bool || inherit is! bool  || confirmed is! bool) throw bad;
    final totals = j['totals'];
    TotalsLabels? labels;
    if (totals != null) {
      if (totals is! Map || totals.values.any((v) => v is! String)) throw bad;
      labels = TotalsLabels.fromJson(totals);
    }
    return StatementMapping(
      roles: [for (final r in roles) byName(ColumnRole.values, r)],
      dateOrder: byName(DateOrder.values, j['dateOrder']),
      shape: byName(DirectionShape.values, j['shape']),
      negativeIsOut: neg,
      balance: byName(BalanceConvention.values, j['balance']),
      directionConfirmed: confirmed,
      inheritDate: inherit,
      totals: labels,
    );
  }

  @override
  bool operator ==(Object o) =>
      o is StatementMapping &&
      _listEq(o.roles, roles) &&
      o.dateOrder == dateOrder &&
      o.shape == shape &&
      o.negativeIsOut == negativeIsOut &&
      o.balance == balance &&
      o.directionConfirmed == directionConfirmed &&
      o.inheritDate == inheritDate &&
      o.totals == totals;

  @override
  int get hashCode => Object.hash(Object.hashAll(roles), dateOrder, shape, negativeIsOut, balance, directionConfirmed, inheritDate, totals);
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
