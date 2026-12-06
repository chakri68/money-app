import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/settings_frame.dart' show DestructiveButton;
import '../../capture/ai_jobs.dart';
import '../../capture/capture_api.dart';

/// Choose, import, delete and self-test local LiteRT-LM models.
class ModelCard extends StatefulWidget {
  const ModelCard({super.key, required this.api, required this.jobs, this.onChanged});
  final CaptureApi api;
  final AiJobs jobs;
  final VoidCallback? onChanged;

  @override
  State<ModelCard> createState() => _ModelCardState();
}

class _ModelCardState extends State<ModelCard> {
  List<LlmModel>? _models;
  String? _status;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final m = await widget.api.llmModels();
      if (mounted) setState(() => _models = m);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _status = 'Error: ${e.code}');
    }
  }

  Future<void> _do(String label, Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _status = label;
    });
    try {
      final msg = await action();
      if (mounted) setState(() => _status = msg);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _status = '${e.code}: ${e.message ?? ''}');
    } finally {
      await _load();
      widget.onChanged?.call();
      if (mounted) setState(() => _busy = false);
    }
  }

  String _gb(int bytes) => '${(bytes / (1 << 30)).toStringAsFixed(1)} GB';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final models = _models;
    final active = models?.where((m) => m.active).firstOrNull;
    return ListenableBuilder(
      listenable: widget.jobs,
      builder: (context, _) => _card(t, models, active),
    );
  }

  Widget _card(TextTheme t, List<LlmModel>? models, LlmModel? active) {
    final jobs = widget.jobs;
    // Model files must not change under a running job.
    final locked = _busy || jobs.modelBusy;
    final testing = jobs.runningKind('selftest');

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Local model', style: t.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Reads bank message formats the app does not know yet. Runs on this '
              'phone only. Any LiteRT-LM chat model (.litertlm) works.',
              style: t.bodySmall,
            ),
            const SizedBox(height: 12),
            if (models == null)
              const LinearProgressIndicator()
            else if (models.isEmpty)
              Text('No model installed.', style: t.bodyMedium)
            else
              RadioGroup<String>(
                groupValue: active?.name,
                onChanged: (v) {
                  if (locked || v == null) return;
                  _do('Switching…', () async {
                    await widget.api.llmSelect(v);
                    return null;
                  });
                },
                child: Column(children: [
                  for (final m in models)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: m.name,
                      enabled: !locked,
                      title: Text(m.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                      subtitle: Text([
                        '${_gb(m.bytes)}${m.loaded ? ' · loaded' : ''}',
                        if (jobs.selfTests[m.name] != null) 'Self-test: ${jobs.selfTests[m.name]}',
                      ].join('\n')),
                      secondary: IconButton(
                        tooltip: 'Delete',
                        // Deleting the file can't be undone: said in red.
                        icon: Icon(Icons.delete_outline, color: locked ? null : DestructiveButton.colorOf(context)),
                        onPressed: locked
                            ? null
                            : () => _do('Deleting…', () async {
                                  await widget.api.llmDelete(m.name);
                                  return 'Deleted ${m.name}';
                                }),
                      ),
                    ),
                ]),
              ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.file_open_outlined),
                label: const Text('Import .litertlm'),
                onPressed: locked
                    ? null
                    : () => _do('Copying model…', () async {
                          final name = await widget.api.llmImport();
                          return name == null ? null : 'Imported $name';
                        }),
              ),
              if (active != null)
                testing
                    ? OutlinedButton.icon(
                        icon: const Icon(Icons.stop),
                        label: Text((jobs.progress('selftest')?.total ?? 0) == 0
                            ? 'Loading model… (stop)'
                            : 'Testing ${jobs.progress('selftest')!.done}/${jobs.progress('selftest')!.total} (stop)'),
                        onPressed: () => jobs.cancel('selftest'),
                      )
                    : OutlinedButton.icon(
                        icon: const Icon(Icons.fact_check_outlined),
                        label: const Text('Self-test'),
                        onPressed: locked ? null : () => jobs.start('selftest'),
                      ),
            ]),
            if (_status != null) ...[
              const SizedBox(height: 8),
              Text(_status!, style: t.bodySmall),
            ],
          ],
        ),
      ),
    );
  }
}
