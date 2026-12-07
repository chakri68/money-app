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
  static const version = 1;

  /// One role per column, by column index; columns past the end are
  /// [ColumnRole.ignore].
  final List<ColumnRole> roles;
  final DateOrder dateOrder;
  final DirectionShape shape;

  /// For [DirectionShape.signed]: a negative amount is money out (bank
  /// exports) or, when false, money in (card exports listing charges as
  /// positive).
  final bool negativeIsOut;
  final TotalsLabels? totals;

  const StatementMapping({
    required this.roles,
    this.dateOrder = DateOrder.dayFirst,
    required this.shape,
    this.negativeIsOut = true,
    this.totals,
  });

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
    TotalsLabels? totals,
  }) =>
      StatementMapping(
        roles: roles ?? this.roles,
        dateOrder: dateOrder ?? this.dateOrder,
        shape: shape ?? this.shape,
        negativeIsOut: negativeIsOut ?? this.negativeIsOut,
        totals: totals ?? this.totals,
      );

  Map<String, Object?> toJson() => {
        'v': version,
        'roles': [for (final r in roles) r.name],
        'dateOrder': dateOrder.name,
        'shape': shape.name,
        'negativeIsOut': negativeIsOut,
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
    return StatementMapping(
      roles: [for (final r in roles) byName(ColumnRole.values, r)],
      dateOrder: byName(DateOrder.values, j['dateOrder']),
      shape: byName(DirectionShape.values, j['shape']),
      negativeIsOut: neg is bool ? neg : true,
      totals: TotalsLabels.fromJson(j['totals']),
    );
  }

  @override
  bool operator ==(Object o) =>
      o is StatementMapping &&
      _listEq(o.roles, roles) &&
      o.dateOrder == dateOrder &&
      o.shape == shape &&
      o.negativeIsOut == negativeIsOut &&
      o.totals == totals;

  @override
  int get hashCode => Object.hash(Object.hashAll(roles), dateOrder, shape, negativeIsOut, totals);
}

bool _listEq<T>(List<T> a, List<T> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
