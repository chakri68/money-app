/// Handing text to another app (T12): the Android share sheet, or WhatsApp
/// to one number or to a chat the user picks (F6). The app never sends anything itself: the user sends it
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

  /// A picture ([png]) with [text] to WhatsApp's chat picker (the owner
  /// picks the chat), else the share sheet (F6, "Split on WhatsApp").
  Future<SharedVia> whatsAppImage(String text, Uint8List png);

  /// Opens WhatsApp's chat with [phone] (E.164) with [text] typed in; when
  /// WhatsApp is not installed, the share sheet instead (as [share]).
  Future<SharedVia> whatsApp(String phone, String text);

  /// Opens WhatsApp's chat picker with [text] to send (F6: the owner picks
  /// a group chat; apps cannot name a group); when WhatsApp is not
  /// installed, the share sheet instead.
  Future<SharedVia> whatsAppChats(String text);

  /// Opens WhatsApp itself (F6: its Payments → Split); false when it is not
  /// installed.
  Future<bool> openWhatsApp();
}

/// Nothing could be opened to share with (no app takes text).
class ShareUnavailable implements Exception {
  const ShareUnavailable();
}

/// Opens a UPI pay link (`upi://pay?…`, F7's `UpiLink`) in a UPI app the
/// user picks (T14: paying a friend back). The app pays nothing itself: the
/// user checks and pays in the UPI app. Throws [ShareUnavailable] when no
/// app takes it.
abstract interface class PayLinkOpener {
  Future<void> openPayLink(String link);
}

/// Opens the studio's site (`studioSite`, `lib/app/studio.dart`) in the
/// browser. Throws [ShareUnavailable] when nothing opens it.
abstract interface class StudioSiteOpener {
  Future<void> openStudioSite();
}

/// Opens the local model's download in the browser (`model_nudge.dart`):
/// the only other web page the app opens, a fixed address in `Share.kt`.
/// Throws [ShareUnavailable] when nothing opens it.
abstract interface class ModelDownloadOpener {
  Future<void> openModelDownload();
}

/// The phone's share sheet, WhatsApp and UPI apps, through `Share.kt`.
class PlatformTextSharer implements TextSharer, PayLinkOpener, StudioSiteOpener, ModelDownloadOpener {
  const PlatformTextSharer();
  static const _ch = MethodChannel('money/people');

  @override
  Future<void> share(String text) async {
    await _call('shareText', {'text': text});
  }

  @override
  Future<SharedVia> whatsApp(String phone, String text) async =>
      await _call('whatsApp', {'phone': phone, 'text': text}) == 'whatsapp' ? SharedVia.whatsApp : SharedVia.shareSheet;

  @override
  Future<SharedVia> whatsAppImage(String text, Uint8List png) async {
    try {
      final r = await _ch.invokeMethod<String>('whatsAppImage', {'text': text, 'png': png});
      return r == 'whatsapp' ? SharedVia.whatsApp : SharedVia.shareSheet;
    } on MissingPluginException {
      throw const ShareUnavailable();
    } on PlatformException catch (e) {
      // The code only: never the text or the picture.
      debugPrint('Share failed: ${e.code}');
      throw const ShareUnavailable();
    }
  }

  @override
  Future<SharedVia> whatsAppChats(String text) async =>
      await _call('whatsAppChats', {'text': text}) == 'whatsapp' ? SharedVia.whatsApp : SharedVia.shareSheet;

  @override
  Future<bool> openWhatsApp() async {
    try {
      return await _call('openWhatsApp', const {}) == 'whatsapp';
    } on ShareUnavailable {
      return false;
    }
  }

  @override
  Future<void> openPayLink(String link) async {
    await _call('openUpi', {'link': link});
  }

  /// `Share.kt` opens its own fixed address; nothing is sent from here.
  @override
  Future<void> openStudioSite() async {
    await _call('openStudio', const {});
  }

  /// `Share.kt` opens its own fixed address; nothing is sent from here.
  @override
  Future<void> openModelDownload() async {
    await _call('openModelDownload', const {});
  }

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
class MemoryTextSharer implements TextSharer, PayLinkOpener, StudioSiteOpener, ModelDownloadOpener {
  MemoryTextSharer({this.whatsAppInstalled = true});
  final bool whatsAppInstalled;

  /// What was shared, in order: (where, the number for WhatsApp, the text).
  final shared = <(SharedVia, String?, String)>[];

  @override
  Future<void> share(String text) async => shared.add((SharedVia.shareSheet, null, text));

  /// Pay links opened, in order.
  final opened = <String>[];

  @override
  Future<void> openPayLink(String link) async => opened.add(link);

  /// How many times the studio's site was opened.
  var studioSiteOpened = 0;

  @override
  Future<void> openStudioSite() async => studioSiteOpened++;

  /// How many times the model's download was opened.
  var modelDownloadOpened = 0;

  @override
  Future<void> openModelDownload() async => modelDownloadOpened++;

  @override
  Future<SharedVia> whatsApp(String phone, String text) async {
    final via = whatsAppInstalled ? SharedVia.whatsApp : SharedVia.shareSheet;
    shared.add((via, via == SharedVia.whatsApp ? phone : null, text));
    return via;
  }

  @override
  Future<SharedVia> whatsAppChats(String text) async {
    final via = whatsAppInstalled ? SharedVia.whatsApp : SharedVia.shareSheet;
    shared.add((via, null, text));
    return via;
  }

  /// Pictures shared, in order (their text is in [shared]).
  final images = <Uint8List>[];

  @override
  Future<SharedVia> whatsAppImage(String text, Uint8List png) async {
    final via = whatsAppInstalled ? SharedVia.whatsApp : SharedVia.shareSheet;
    shared.add((via, null, text));
    images.add(png);
    return via;
  }

  /// How many times WhatsApp itself was opened.
  var whatsAppOpened = 0;

  @override
  Future<bool> openWhatsApp() async {
    if (whatsAppInstalled) whatsAppOpened++;
    return whatsAppInstalled;
  }
}
