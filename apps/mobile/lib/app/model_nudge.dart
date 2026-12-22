/// Offering the local model to someone who has none (tester feedback
/// 2026-12-22, owner: "once after setup + a card"): a sheet once, right
/// after setup, and a card on Overview until a model is installed or the
/// card is closed. Capture-free: the phone's [LocalModel] is in
/// `lib/capture/setup.dart`, the preview's in `lib/preview/sample_setup.dart`.
/// The app has no internet permission: Download hands a fixed address to
/// the browser (`Share.kt`), and the file is then imported as in Settings.
library;

import 'package:flutter/foundation.dart';

import 'prefs.dart';

/// Whether this build can use a local model, and whether one is installed.
enum ModelState {
  /// This build cannot use one (core), or it could not be told.
  unavailable,

  /// It can, and none is installed.
  missing,

  /// One is installed and active.
  installed,
}

/// Getting a local model onto the phone.
abstract interface class LocalModel {
  Future<ModelState> state();

  /// Opens the model's download page in the browser. Throws
  /// `ShareUnavailable` (`share.dart`) when nothing opens it.
  Future<void> openDownload();

  /// The file picker for a downloaded `.litertlm`; its name, or null when
  /// nothing was chosen. The same import as setup's and Settings'.
  Future<String?> importModel();
}

/// Where the model is downloaded from, as the screens name it (the address
/// itself is fixed in `Share.kt`).
const modelDownloadSite = 'huggingface.co';

/// About how big the model's file is.
const modelDownloadSize = 'about 2.5 GB';

/// What the sheet and the card show, from saved settings ([Prefs]) and the
/// [LocalModel]. Reads are small; the import is the same short platform
/// call as setup's (ADR-002: the reading it starts is a job).
class ModelNudge extends ChangeNotifier {
  ModelNudge({required this.prefs, required this.model});
  final Prefs prefs;
  final LocalModel model;

  ModelState _state = ModelState.unavailable;
  var _closed = true;

  ModelState get state => _state;

  /// Overview shows the card.
  bool get showCard => _state == ModelState.missing && !_closed;

  /// Reads again (at start, on resume, after Settings). Never throws: an
  /// unknown state shows nothing.
  Future<void> refresh() async {
    try {
      final state = await model.state();
      final closed = await prefs.read(Prefs.modelCardClosed);
      _state = state;
      _closed = closed;
    } on Object catch (e) {
      debugPrint('Model state unknown: ${e.runtimeType}');
      _state = ModelState.unavailable;
    }
    notifyListeners();
  }

  /// True once, right after setup, when no model is installed: the sheet
  /// shows then (saved first, so it never shows twice).
  Future<bool> takeAfterSetup() async {
    await refresh();
    if (_state != ModelState.missing) return false;
    try {
      if (await prefs.read(Prefs.modelSheetShown)) return false;
      await prefs.write(Prefs.modelSheetShown, true);
      return true;
    } on Object catch (e) {
      debugPrint('Model sheet not saved: ${e.runtimeType}');
      return false;
    }
  }

  /// Closes the card for good (a model can still be added in Settings).
  Future<void> closeCard() async {
    _closed = true;
    notifyListeners();
    await prefs.write(Prefs.modelCardClosed, true);
  }

  Future<void> openDownload() => model.openDownload();

  /// Imports a model; its name, or null when no file was chosen.
  Future<String?> importModel() async {
    final name = await model.importModel();
    await refresh();
    return name;
  }
}
