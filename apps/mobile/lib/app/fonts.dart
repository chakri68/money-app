import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;

/// The bundled fonts' licences (SIL OFL 1.1), read from their `OFL.txt`
/// assets, for Settings → licences. Call once at startup (the app and the
/// preview); the registry reads them only when the licences page opens.
void registerFontLicences() {
  LicenseRegistry.addLicense(() async* {
    for (final (family, path) in fontLicenceAssets) {
      yield LicenseEntryWithLineBreaks([family], await rootBundle.loadString(path));
    }
  });
}

/// Each bundled font family and its licence asset (`pubspec.yaml`).
const fontLicenceAssets = [
  ('Manrope', 'assets/fonts/manrope/OFL.txt'),
  ('Geist', 'assets/fonts/geist/OFL.txt'),
  ('Cormorant Garamond', 'assets/fonts/cormorant/OFL.txt'),
];
