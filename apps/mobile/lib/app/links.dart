import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'routes.dart';

/// Where `money://` links reach the app: on the phone [PlatformLinks] (the
/// `money/links` channel from `MainActivity`, both flavors); in the preview
/// and tests [StaticLinks]. Only the shell listens (F4).
abstract interface class LinkSource {
  /// The link the app was started with (cold start), once; null after.
  Future<AppRoute?> initial();

  /// Links that arrive while the app runs (warm start).
  Stream<AppRoute> get routes;
}

/// `MainActivity` hands over the launching link on request (`initialLink`)
/// and pushes later ones (`open`). Unknown or malformed links are dropped
/// here, so the shell sees only routes.
class PlatformLinks implements LinkSource {
  PlatformLinks() {
    _ch.setMethodCallHandler((call) async {
      if (call.method == 'open' && call.arguments is String) {
        final r = AppRoute.parseString(call.arguments as String);
        if (r != null) _routes.add(r);
      }
      return null;
    });
  }

  static const _ch = MethodChannel('money/links');
  final _routes = StreamController<AppRoute>.broadcast();

  @override
  Future<AppRoute?> initial() async {
    try {
      final link = await _ch.invokeMethod<String>('initialLink');
      return link == null ? null : AppRoute.parseString(link);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('Initial link unavailable: ${e.code}');
      return null;
    }
  }

  @override
  Stream<AppRoute> get routes => _routes.stream;

  void dispose() {
    _ch.setMethodCallHandler(null);
    _routes.close();
  }
}

/// Links given in code: the preview's `?link=` and tests ([open] sends one
/// as if the app were already running).
class StaticLinks implements LinkSource {
  StaticLinks([this._initial]);
  AppRoute? _initial;
  final _routes = StreamController<AppRoute>.broadcast();

  /// From a link's text (unknown links: none).
  factory StaticLinks.parse(String? link) => StaticLinks(link == null ? null : AppRoute.parseString(link));

  @override
  Future<AppRoute?> initial() async {
    final r = _initial;
    _initial = null;
    return r;
  }

  @override
  Stream<AppRoute> get routes => _routes.stream;

  void open(AppRoute r) => _routes.add(r);

  void dispose() => _routes.close();
}
