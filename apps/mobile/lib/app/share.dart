/// Handing text to another app (T12): the Android share sheet, or WhatsApp
/// to one number. The app never sends anything itself: the user sends it
/// from the app they pick. Kotlin's `Share.kt` on the `money/people` channel
/// (both flavors); in the preview and tests, [MemoryTextSharer].
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

/// Where shared text went.
enum SharedVia {
  /// WhatsApp, at the person's number.
  whatsApp,

  /// The system share sheet (the user picks the app).
  shareSheet,
}

/// Hands text to another app; the user sends it from there.
abstract interface class TextSharer {
  /// Opens the share sheet with [text].
  Future<void> share(String text);

  /// Opens WhatsApp's chat with [phone] (E.164) with [text] typed in; when
  /// WhatsApp is not installed, the share sheet instead (as [share]).
  Future<SharedVia> whatsApp(String phone, String text);
}

/// Nothing could be opened to share with (no app takes text).
class ShareUnavailable implements Exception {
  const ShareUnavailable();
}

/// The phone's share sheet and WhatsApp, through `Share.kt`.
class PlatformTextSharer implements TextSharer {
  const PlatformTextSharer();
  static const _ch = MethodChannel('money/people');

  @override
  Future<void> share(String text) async {
    await _call('shareText', {'text': text});
  }

  @override
  Future<SharedVia> whatsApp(String phone, String text) async =>
      await _call('whatsApp', {'phone': phone, 'text': text}) == 'whatsapp' ? SharedVia.whatsApp : SharedVia.shareSheet;

  Future<String?> _call(String method, Map<String, String> args) async {
    try {
      return await _ch.invokeMethod<String>(method, args);
    } on MissingPluginException {
      throw const ShareUnavailable();
    } on PlatformException catch (e) {
      // The code only: never the text or the number.
      debugPrint('Share failed: ${e.code}');
      throw const ShareUnavailable();
    }
  }
}

/// Records what would be shared (the preview, tests); [whatsAppInstalled]
/// false: [whatsApp] falls back to the share sheet, as on a phone without it.
class MemoryTextSharer implements TextSharer {
  MemoryTextSharer({this.whatsAppInstalled = true});
  final bool whatsAppInstalled;

  /// What was shared, in order: (where, the number for WhatsApp, the text).
  final shared = <(SharedVia, String?, String)>[];

  @override
  Future<void> share(String text) async => shared.add((SharedVia.shareSheet, null, text));

  @override
  Future<SharedVia> whatsApp(String phone, String text) async {
    final via = whatsAppInstalled ? SharedVia.whatsApp : SharedVia.shareSheet;
    shared.add((via, via == SharedVia.whatsApp ? phone : null, text));
    return via;
  }
}
