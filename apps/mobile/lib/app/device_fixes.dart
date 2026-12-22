import 'package:material_ui/material_ui.dart';
import 'package:money_ingestion/money_ingestion.dart' show RuleKind, smsEventId, templateSignature;

import '../capture/ai_jobs.dart';
import '../capture/capture_api.dart';
import '../capture/formats.dart';
import '../features/settings/fix_format_page.dart';
import 'message_fixes.dart';
import 'model_notes.dart';

/// The phone's [MessageFixes] (device only: reaches capture). "Show it the
/// right words" opens the format fixer on the stored message's format: the
/// message itself first, then every stored message that shares its
/// signature. Saving writes the rule and asks for the apply job, which
/// re-reads them in the background (ADR-002).
class DeviceMessageFixes implements MessageFixes {
  DeviceMessageFixes({required this.api, required this.jobs, required this.notes});
  final CaptureApi api;
  final AiJobs jobs;

  @override
  final ModelNotes notes;

  @override
  bool canFix(String messageId) => smsEventId(messageId) != null;

  @override
  Future<FormatFixed?> fixFormat(BuildContext context, String messageId) async {
    final id = smsEventId(messageId);
    if (id == null) return null;
    // Stored messages only: a read of saved state, as Settings' formats do.
    final events = await api.events();
    final event = events.where((e) => e.id == id).firstOrNull;
    if (event == null || !context.mounted) return null;
    final format = formatOf(event, events);
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<bool>(builder: (_) => FixFormatPage(api: api, jobs: jobs, format: format)),
    );
    if (saved != true) return null;
    // "Not a payment" saves an ignore rule for the format.
    final rule = (await loadRuleBook(api)).match(format.sample.body)?.$1;
    return FormatFixed(messages: format.events.length, ignored: rule?.kind == RuleKind.ignore);
  }
}

/// [event]'s format: it first (the page shows its text), then the other
/// stored messages with its signature.
FormatCluster formatOf(StoredEvent event, List<StoredEvent> events) {
  final signature = templateSignature(event.body);
  return FormatCluster(signature, [
    event,
    for (final e in events)
      if (e.id != event.id && templateSignature(e.body) == signature) e,
  ]);
}
