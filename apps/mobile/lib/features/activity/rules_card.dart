import 'package:material_ui/material_ui.dart';
import 'package:money_ingestion/money_ingestion.dart';

import '../../capture/ai_jobs.dart';
import '../../capture/capture_api.dart';
import '../../capture/formats.dart';

/// Confirmed formats, each with Undo: the rule is deleted and its messages are
/// re-parsed the ordinary way by the background apply job.
class RulesCard extends StatelessWidget {
  const RulesCard({super.key, required this.api, required this.jobs, required this.rules});
  final CaptureApi api;
  final AiJobs jobs;
  final List<RuleSummary> rules;

  Future<void> _undo(RuleSummary r) async {
    await api.deleteRule(r.id);
    await jobs.requestApply();
  }

  @override
  Widget build(BuildContext context) {
    if (rules.isEmpty) return const SizedBox.shrink();
    final t = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final total = rules.fold<int>(0, (a, r) => a + r.messages.length);
    return Card.outlined(
      margin: EdgeInsets.zero,
      child: ExpansionTile(
        shape: const Border(),
        title: Text('${rules.length} confirmed formats', style: t.titleMedium),
        subtitle: Text('$total messages handled by rules · tap to review or undo', style: t.bodySmall),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          for (final r in rules)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                r.messages.isEmpty ? '(no messages yet)' : r.messages.first.$1.body.split('\n').take(2).join(' '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
              ),
              subtitle: Text(
                  '${r.kind == RuleKind.ignore ? 'Ignored' : 'Payment'} · ${r.messages.length} messages',
                  style: t.labelSmall),
              trailing: TextButton(onPressed: () => _undo(r), child: const Text('Undo')),
            ),
        ],
      ),
    );
  }
}
