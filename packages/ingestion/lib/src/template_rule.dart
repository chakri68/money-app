/// Deterministic rules compiled from one confirmed message.
library;

import 'package:money_domain/money_domain.dart';

import 'observation.dart';
import 'region.dart';
import 'proposal.dart';
import 'template.dart';

class RuleCompileError implements Exception {
  final String message;
  const RuleCompileError(this.message);
  @override
  String toString() => 'RuleCompileError: $message';
}

/// What a confirmed format means.
enum RuleKind {
  /// Completed transactions: fields are extracted by the pattern.
  transaction,

  /// Not a transaction (promotions, reminders, notices): every message of the
  /// format is ignored.
  ignore,
}

final class TemplateRule {
  final String id;
  final String signature;
  final String pattern;
  final RuleKind kind;

  /// Null only for [RuleKind.ignore].
  final Direction? direction;
  final Set<Field> fields;

  /// [signatureVersion] the rule was built with. Rules from an older version
  /// are matched by their pattern alone until upgraded with [withSignatureOf].
  final int version;
  late final RegExp _re = RegExp(pattern, dotAll: true);

  bool get legacy => version != signatureVersion;

  TemplateRule({
    required this.id,
    required this.signature,
    required this.pattern,
    required this.direction,
    required this.fields,
    this.kind = RuleKind.transaction,
    this.version = signatureVersion,
  }) : assert(kind == RuleKind.ignore || direction != null);

  /// This rule re-keyed to the current signature of [body], a message it
  /// matches. Used to upgrade legacy rules.
  TemplateRule withSignatureOf(String body) => TemplateRule(
        id: id,
        signature: templateSignature(body),
        pattern: pattern,
        direction: direction,
        fields: fields,
        kind: kind,
      );

  /// Ignores every message with the same format as [body].
  factory TemplateRule.ignore({required String id, required String body}) => TemplateRule(
        id: id,
        signature: templateSignature(body),
        pattern: '',
        direction: null,
        fields: const {},
        kind: RuleKind.ignore,
      );

  /// Builds a rule from a confirmed message and its accepted field spans.
  ///
  /// Field spans must align with token boundaries, except an amount span
  /// that is exactly the number inside an "Rs.123.45" token.
  factory TemplateRule.compile({
    required String id,
    required String body,
    required Map<Field, FieldSpan> spans,
    required Direction direction,
  }) {
    if (!spans.containsKey(Field.amount)) {
      throw const RuleCompileError('amount span required');
    }
    final tokens = tokenize(body);
    final buf = StringBuffer('^');
    var i = 0;
    final ordered = spans.entries.toList()
      ..sort((a, b) => a.value.start.compareTo(b.value.start));
    var next = 0;

    while (i < tokens.length) {
      final t = tokens[i];
      final span = next < ordered.length ? ordered[next] : null;

      if (span != null && span.value.start < t.end && span.value.start >= t.start) {
        final field = span.key;
        final s = span.value;
        // Amount inside an "Rs.123" token.
        if (field == Field.amount &&
            t.kind == TokenKind.amount &&
            s.end == t.end &&
            s.start > t.start) {
          final prefix = body.substring(t.start, s.start);
          if (!RegExp('^$amountPrefix\\s*\$').hasMatch(prefix)) {
            throw const RuleCompileError('amount span misaligned');
          }
          buf.write('$amountPrefix\\s*(?<amount>$amountNumber)');
          i++;
          next++;
          continue;
        }
        // Account digits at the end of an ID token such as "XX1234".
        if (field == Field.account &&
            t.kind == TokenKind.id &&
            s.end == t.end &&
            s.start > t.start &&
            RegExp(r'^[0-9]+$').hasMatch(body.substring(s.start, s.end)) &&
            RegExp(r'^[A-Za-z]+$').hasMatch(body.substring(t.start, s.start))) {
          buf.write('[A-Za-z]*(?<account>[0-9]+)');
          i++;
          next++;
          continue;
        }
        if (s.start != t.start) throw RuleCompileError('${field.name} span misaligned');
        // Find the token where the span ends.
        var j = i;
        while (j < tokens.length && tokens[j].end < s.end) {
          j++;
        }
        if (j >= tokens.length || tokens[j].end != s.end) {
          throw RuleCompileError('${field.name} span misaligned');
        }
        final inner = switch (field) {
          Field.amount => amountNumber,
          Field.counterparty => freeRunPattern,
          _ => [for (var k = i; k <= j; k++) tokenPattern(tokens[k])].join(),
        };
        buf.write('(?<${field.name}>$inner)');
        i = j + 1;
        next++;
        continue;
      }
      if (span != null && span.value.start < t.start) {
        throw RuleCompileError('${span.key.name} span overlaps previous field');
      }
      if (t.isFreeWord) {
        // Names and other free text: wildcard up to the next literal, never
        // running into the next captured field.
        final limit = span == null
            ? null
            : tokens.indexWhere((x) => x.end > span.value.start, i);
        final end = freeRunEnd(tokens, i, limit: limit == -1 ? null : limit);
        buf.write(freeRunPattern);
        i = end;
        continue;
      }
      buf.write(tokenPattern(t));
      i++;
    }
    buf.write(r'$');

    final rule = TemplateRule(
      id: id,
      signature: templateSignature(body),
      pattern: buf.toString(),
      direction: direction,
      fields: spans.keys.toSet(),
    );
    // A rule must at least reproduce its own source message.
    if (rule.apply(body) == null) {
      throw const RuleCompileError('rule does not match its source');
    }
    return rule;
  }

  /// Returns null when the message is not in this rule's format.
  Observation? apply(String body) {
    if (!legacy && templateSignature(body) != signature) return null;
    if (kind == RuleKind.ignore) {
      return Observation(
          status: ObservationStatus.ignored, parser: 'rule:$id', kind: ObservationKind.other, reason: 'ignored format');
    }
    if (pattern.isEmpty) return null;
    final m = _re.firstMatch(body);
    if (m == null) return null;
    String? g(Field f) => fields.contains(f) ? m.namedGroup(f.name) : null;

    final int amount;
    try {
      amount = Money.parse(g(Field.amount)!, india.currency).minor;
    } on FormatException {
      return null;
    } on AmountOutOfRange {
      return null;
    }
    final acc = g(Field.account);
    return Observation(
      status: ObservationStatus.parsed,
      parser: 'rule:$id',
      // The confirmed format's amount group.
      amountChecked: true,
      amountMinor: amount,
      direction: direction,
      accountLast4: acc == null ? null : RegExp(r'(\d{4})$').firstMatch(acc)?.group(1),
      reference: g(Field.reference),
      counterparty: g(Field.counterparty)?.trim(),
    );
  }

  Map<String, Object?> toJson() => {
        'id': id,
        'signature': signature,
        'pattern': pattern,
        'kind': kind.name,
        'version': version,
        'direction': direction?.name,
        'fields': [for (final f in fields) f.name],
      };

  factory TemplateRule.fromJson(Map<String, Object?> j) => TemplateRule(
        id: j['id']! as String,
        signature: j['signature']! as String,
        pattern: j['pattern']! as String,
        kind: RuleKind.values.byName(j['kind'] as String? ?? 'transaction'),
        version: j['version'] as int? ?? 1,
        direction: j['direction'] == null ? null : Direction.values.byName(j['direction']! as String),
        fields: {for (final f in j['fields']! as List) Field.values.byName(f as String)},
      );
}
