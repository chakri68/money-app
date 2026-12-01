/// Message -> observation, using confirmed rules first.
library;

import 'generic_sms_parser.dart';
import 'observation.dart';
import 'template.dart';
import 'template_rule.dart';

/// Rules indexed by format signature.
final class RuleBook {
  final Map<String, List<TemplateRule>> _bySignature = {};

  RuleBook([Iterable<TemplateRule> rules = const []]) {
    rules.forEach(add);
  }

  void add(TemplateRule r) => (_bySignature[r.signature] ??= []).add(r);

  bool covers(String signature) => _bySignature.containsKey(signature);

  int get length => _bySignature.values.fold(0, (a, l) => a + l.length);

  SmsObservation parse(String body) {
    for (final r in _bySignature[templateSignature(body)] ?? const <TemplateRule>[]) {
      final o = r.apply(body);
      if (o != null) return o;
    }
    return parseGenericSms(body);
  }
}
