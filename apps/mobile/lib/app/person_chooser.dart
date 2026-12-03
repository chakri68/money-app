import 'package:material_ui/material_ui.dart';

import 'people.dart';
import 'theme.dart';

/// Choosing a person (foundation F7): type a name, tap someone remembered,
/// or pick from the phone's contacts. The one chooser for the split editor,
/// and for groups and reminders later. Says whom by name ([onChosen]): a
/// contact is first found or remembered by their number
/// ([People.fromContacts]), so the name given is that person's.
class PersonChooser extends StatefulWidget {
  const PersonChooser({
    super.key,
    required this.onChosen,
    this.known = const [],
    this.chosen = const [],
    this.people,
    this.hint = 'Add a person by name',
  });

  final ValueChanged<String> onChosen;

  /// Remembered people, offered as suggestions.
  final List<String> known;

  /// Already chosen: not suggested again.
  final List<String> chosen;

  /// Without it there is no "From contacts" (typing a name still works).
  final People? people;
  final String hint;

  @override
  State<PersonChooser> createState() => _PersonChooserState();
}

class _PersonChooserState extends State<PersonChooser> {
  final _name = TextEditingController();
  var _picking = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _add(String raw) {
    final name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (name.isEmpty) return;
    setState(() {
      _name.clear();
      _error = null;
    });
    widget.onChosen(name);
  }

  Future<void> _fromContacts(People people) async {
    setState(() {
      _picking = true;
      _error = null;
    });
    String? error;
    try {
      final person = await people.fromContacts();
      if (person != null && mounted) widget.onChosen(person.name);
    } on ContactsUnavailable {
      error = 'No contacts app to pick from. Type their name instead.';
    } on Object catch (e) {
      // No content in logs: the type only.
      debugPrint('Contact not added: ${e.runtimeType}');
      error = "Couldn't add that contact. Try again.";
    }
    if (mounted) {
      setState(() {
        _picking = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final c = AppColors.of(context);
    final typed = _name.text.trim().toLowerCase();
    final taken = {for (final n in widget.chosen) n.toLowerCase()};
    final suggestions = [
      for (final n in widget.known)
        if (!taken.contains(n.toLowerCase()) && (typed.isEmpty || n.toLowerCase().contains(typed))) n,
    ].take(8).toList();
    final people = widget.people;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          textCapitalization: TextCapitalization.words,
          textInputAction: TextInputAction.done,
          onChanged: (_) => setState(() {}),
          onSubmitted: _add,
          decoration: InputDecoration(
            hintText: widget.hint,
            prefixIcon: Icon(Icons.person_add_alt, color: c.muted),
            suffixIcon: _name.text.trim().isEmpty
                ? null
                : IconButton(tooltip: 'Add', icon: const Icon(Icons.add), onPressed: () => _add(_name.text)),
          ),
        ),
        if (people != null || suggestions.isNotEmpty) ...[
          const SizedBox(height: Space.sm),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: [
              if (people != null)
                ActionChip(
                  avatar: _picking
                      ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                      : Icon(Icons.contacts_outlined, size: 16, color: c.accent),
                  label: const Text('From contacts'),
                  onPressed: _picking ? null : () => _fromContacts(people),
                ),
              for (final n in suggestions)
                ActionChip(avatar: const Icon(Icons.add, size: 16), label: Text(n), onPressed: () => _add(n)),
            ],
          ),
        ],
        if (_error case final e?) ...[
          const SizedBox(height: Space.sm),
          Text(e, style: t.bodySmall?.copyWith(color: c.negative)),
        ],
      ],
    );
  }
}
