import '../app/model_nudge.dart';
import '../app/setup_actions.dart';
import '../app/share.dart' show MemoryTextSharer;

/// The preview's first-run actions (`?state=firstrun`): made-up answers, a
/// short pause where the phone would wait, nothing saved.
class SampleSetup implements SetupActions {
  SampleSetup({this.pause = const Duration(milliseconds: 600)});
  final Duration pause;
  var _granted = false;
  String? _model;

  @override
  Future<bool> smsGranted() async => _granted;

  @override
  Future<bool> requestSms() async {
    await Future<void>.delayed(pause);
    return _granted = true;
  }

  @override
  List<TrackChoice> get trackChoices => const [
    TrackChoice('Start of this month', '1 Nov 2026'),
    TrackChoice('Last 3 months', '1 Sep 2026'),
    TrackChoice("Don't import past messages", '24 Nov 2026'),
  ];

  @override
  Future<SavedTrackFrom?> savedTrackFrom() async => null;

  @override
  Future<void> saveTrackFrom(int index) async {}

  @override
  Future<SetupImport> importMessages({DateTime? since}) async {
    await Future<void>.delayed(pause);
    return const SetupImport(scanned: 1240, found: 186, added: 186);
  }

  @override
  Future<String?> importModel() async {
    await Future<void>.delayed(pause);
    return _model = 'sample-model.litertlm';
  }

  @override
  Future<bool> hasModel() async => _model != null;

  @override
  Future<void> finish() async {}
}

/// The preview's local model (`?model=none`: none installed, so Overview
/// shows its card); Download opens nothing, Import "installs" a sample
/// file after a short pause.
class SampleModel implements LocalModel {
  SampleModel({required this.installed, this.pause = const Duration(milliseconds: 600)});
  final Duration pause;

  /// A model is installed.
  bool installed;

  /// What Download would have opened.
  final opener = MemoryTextSharer();

  @override
  Future<ModelState> state() async => installed ? ModelState.installed : ModelState.missing;

  @override
  Future<void> openDownload() => opener.openModelDownload();

  @override
  Future<String?> importModel() async {
    await Future<void>.delayed(pause);
    installed = true;
    return 'sample-model.litertlm';
  }
}
