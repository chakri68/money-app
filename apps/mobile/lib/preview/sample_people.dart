import 'package:money_domain/money_domain.dart' show normalisePhone, normaliseVpa, personForVpa, PersonHandles;

import '../app/people.dart';

/// The contact the preview's picker gives (made up): "Asha Rao", so the
/// preview asks whether she is the remembered "Asha".
const sampleContact = PickedContact(name: 'Asha Rao', phone: '+91 98765 43210');

/// People in memory for the web preview (PeopleActions): the same rules as
/// the ledger's people API for finding someone by name, phone or UPI id
/// (phones and UPI ids normalised by packages/domain), lost when the preview
/// reloads. Splits in the preview are kept by name, so a merge here moves
/// only the phone and UPI ids.
class SamplePeople implements PeopleActions {
  SamplePeople(Iterable<String> names, {required this.onChanged}) {
    for (final n in names) {
      _add(n);
    }
  }

  final void Function() onChanged;
  final _people = <int, KnownPerson>{};
  var _next = 1;

  static String _key(String name) => name.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

  KnownPerson? _byName(String name) => _people.values.where((p) => _key(p.name) == _key(name)).firstOrNull;

  KnownPerson _add(String name, {String? phone, Set<String> vpas = const {}}) {
    final p = KnownPerson(id: _next++, name: name.trim().replaceAll(RegExp(r'\s+'), ' '), phone: phone, vpas: vpas);
    return _people[p.id] = p;
  }

  KnownPerson _put(KnownPerson p) {
    _people[p.id] = p;
    onChanged();
    return p;
  }

  KnownPerson _existing(int id) => _people[id] ?? (throw StateError('no such person'));

  /// Everyone's name, in the order they were added.
  Iterable<String> get names => _people.values.map((p) => p.name);

  @override
  Future<List<KnownPerson>> allPeople() async =>
      _people.values.toList()..sort((a, b) => _key(a.name).compareTo(_key(b.name)));

  @override
  Future<KnownPerson> personNamed(String name) async {
    if (_key(name).isEmpty) throw ArgumentError.value(name, 'name', 'blank');
    final found = _byName(name);
    if (found != null) return found;
    final p = _add(name);
    onChanged();
    return p;
  }

  @override
  Future<KnownPerson> personWithPhone(String rawPhone, {String? name}) async {
    final phone = normalisePhone(rawPhone);
    final given = (name ?? '').trim();
    if (phone == null) return personNamed(given);
    final known = _people.values.where((p) => p.phone == phone).firstOrNull;
    if (known != null) return known;
    final base = given.isEmpty ? phone : given;
    final named = _byName(base);
    if (named != null && named.phone == null) {
      return _put(KnownPerson(id: named.id, name: named.name, phone: phone, vpas: named.vpas));
    }
    final p = _add(named == null ? base : '${named.name} (…${phone.substring(phone.length - 4)})', phone: phone);
    onChanged();
    return p;
  }

  List<PersonHandles> get _handles => [
    for (final p in _people.values)
      PersonHandles(p.id, phone: p.phone, vpas: p.vpas, notTheirs: _notTheirs[p.id] ?? const {}),
  ];

  @override
  Future<KnownPerson> personWithVpa(String rawVpa, {String? name}) async {
    final vpa = normaliseVpa(rawVpa) ?? (throw ArgumentError.value(rawVpa, 'vpa', 'not a UPI id'));
    final id =
        personForVpa(vpa, _handles) ??
        (await personNamed((name ?? '').trim().isEmpty ? vpa.split('@').first : name!)).id;
    return addVpa(id, vpa);
  }

  @override
  Future<KnownPerson> addVpa(int id, String rawVpa) async {
    final vpa = normaliseVpa(rawVpa) ?? (throw ArgumentError.value(rawVpa, 'vpa', 'not a UPI id'));
    final p = _existing(id);
    _notTheirs[id]?.remove(vpa);
    for (final o in _people.values.toList()) {
      if (o.id != id && o.vpas.contains(vpa)) {
        _people[o.id] = KnownPerson(id: o.id, name: o.name, phone: o.phone, vpas: {...o.vpas}..remove(vpa));
      }
    }
    return _put(KnownPerson(id: id, name: p.name, phone: p.phone, vpas: {...p.vpas, vpa}));
  }

  /// UPI ids removed by hand, by person: never matched to them again.
  final _notTheirs = <int, Set<String>>{};

  @override
  Future<KnownPerson> removeVpa(int id, String vpa) async {
    final p = _existing(id);
    final v = normaliseVpa(vpa) ?? vpa;
    (_notTheirs[id] ??= {}).add(v);
    return _put(KnownPerson(id: id, name: p.name, phone: p.phone, vpas: {...p.vpas}..remove(v)));
  }

  @override
  Future<KnownPerson> setPersonPhone(int id, String? rawPhone) async {
    final p = _existing(id);
    String? phone;
    if (rawPhone != null && rawPhone.trim().isNotEmpty) {
      phone = normalisePhone(rawPhone) ?? (throw ArgumentError.value(rawPhone, 'phone', 'not a phone number'));
      if (_people.values.any((o) => o.id != id && o.phone == phone)) {
        throw const PeopleConflict('someone else has that number');
      }
    }
    final old = p.phone?.substring(p.phone!.length - 10);
    return _put(
      KnownPerson(
        id: id,
        name: p.name,
        phone: phone,
        vpas: phone == p.phone ? p.vpas : {...p.vpas.where((v) => old == null || !v.startsWith('$old@'))},
      ),
    );
  }

  @override
  Future<KnownPerson> renamePerson(int id, String name) async {
    final p = _existing(id);
    if (_key(name).isEmpty) throw ArgumentError.value(name, 'name', 'blank');
    final other = _byName(name);
    if (other != null && other.id != id) throw const PeopleConflict('someone else has that name');
    return _put(KnownPerson(id: id, name: name.trim().replaceAll(RegExp(r'\s+'), ' '), phone: p.phone, vpas: p.vpas));
  }

  @override
  Future<KnownPerson> mergePeople(int from, {required int into}) async {
    if (from == into) throw StateError('a person cannot be merged into themselves');
    final a = _existing(from);
    final b = _existing(into);
    _people.remove(from);
    return _put(KnownPerson(id: into, name: b.name, phone: b.phone ?? a.phone, vpas: {...b.vpas, ...a.vpas}));
  }

  @override
  Future<KnownPerson?> personOfVpa(String vpa) async => _people[personForVpa(vpa, _handles)];
}
