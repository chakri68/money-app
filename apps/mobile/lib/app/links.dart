import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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

/// Keeps `money://` links away from the Navigator: Flutter's own deep
/// linking (off in the manifest, `flutter_deeplinking_enabled`) would push
/// the link's path as a named route, building a second home or throwing.
/// Registered before the app's `WidgetsApp` (the binding asks observers in
/// the order they were added; the first to answer true takes the link), so
/// a link that still arrives that way is dropped: [LinkSource] delivers it.
class NavigatorLinkGuard with WidgetsBindingObserver {
  NavigatorLinkGuard._();

  static NavigatorLinkGuard? _installed;

  /// Adds the guard once (the app's root calls it before building the app).
  static void install() {
    if (_installed != null) return;
    WidgetsBinding.instance.addObserver(_installed = NavigatorLinkGuard._());
  }

  @visibleForTesting
  static void uninstall() {
    final g = _installed;
    if (g != null) WidgetsBinding.instance.removeObserver(g);
    _installed = null;
  }

  @override
  Future<bool> didPushRouteInformation(RouteInformation routeInformation) async =>
      routeInformation.uri.scheme == appScheme;
}
