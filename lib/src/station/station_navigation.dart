import 'package:flutter/material.dart';

enum StationLocation {
  home('/'),
  map('/map'),
  camera('/camera'),
  assistant('/assistant'),
  logs('/logs'),
  monitor('/monitor'),
  settings('/settings'),
  aiService('/settings/ai'),
  wifi('/settings/wifi'),
  account('/settings/account'),
  update('/settings/update');

  const StationLocation(this.path);
  final String path;

  bool get isStationSection => index < StationLocation.settings.index;

  static StationLocation fromPath(String path) {
    final normalized = path.length > 1 && path.endsWith('/')
        ? path.substring(0, path.length - 1)
        : path;
    return values.firstWhere(
      (location) => location.path == normalized,
      orElse: () => home,
    );
  }
}

class StationNavigation extends RouterDelegate<StationLocation>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<StationLocation> {
  StationNavigation(this._buildStation);

  static StationNavigation of(BuildContext context) =>
      Router.of(context).routerDelegate as StationNavigation;

  final WidgetBuilder _buildStation;
  @override
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  late final _routeInformationProvider = PlatformRouteInformationProvider(
    initialRouteInformation: RouteInformation(
      uri: Uri.parse(
        WidgetsBinding.instance.platformDispatcher.defaultRouteName,
      ),
    ),
  );
  late final config = RouterConfig<StationLocation>(
    routerDelegate: this,
    routeInformationParser: const _StationRouteParser(),
    routeInformationProvider: _routeInformationProvider,
    backButtonDispatcher: RootBackButtonDispatcher(),
  );

  List<StationLocation> _stack = [StationLocation.home];
  StationLocation _beforeAssistant = StationLocation.home;
  StationLocation get section => _stack.first;
  Iterable<StationLocation> get pages => _stack.skip(1);

  @override
  StationLocation get currentConfiguration => _stack.last;

  void show(StationLocation location) {
    if (location == currentConfiguration) return;
    if (location.isStationSection) {
      if (location == StationLocation.assistant) _beforeAssistant = section;
      _stack = [location];
    } else {
      _stack = [..._stack, location];
    }
    notifyListeners();
  }

  void didPop(StationLocation location) {
    if (location != currentConfiguration) return;
    if (_stack.length > 1) {
      _stack = _stack.sublist(0, _stack.length - 1);
    } else if (location == StationLocation.assistant) {
      _stack = [_beforeAssistant];
    } else {
      return;
    }
    notifyListeners();
  }

  @override
  Widget build(BuildContext context) => _buildStation(context);

  @override
  Future<void> setNewRoutePath(StationLocation configuration) async {
    final index = _stack.lastIndexOf(configuration);
    if (index >= 0) {
      _stack = _stack.sublist(0, index + 1);
    } else if (configuration.isStationSection) {
      if (configuration == StationLocation.assistant) {
        _beforeAssistant = section;
      }
      _stack = [configuration];
    } else {
      _stack = [
        section,
        if (configuration != StationLocation.settings) StationLocation.settings,
        configuration,
      ];
    }
  }

  @override
  void dispose() {
    _routeInformationProvider.dispose();
    super.dispose();
  }
}

class _StationRouteParser extends RouteInformationParser<StationLocation> {
  const _StationRouteParser();

  @override
  Future<StationLocation> parseRouteInformation(RouteInformation route) async =>
      StationLocation.fromPath(route.uri.path);

  @override
  RouteInformation restoreRouteInformation(StationLocation route) =>
      RouteInformation(uri: Uri(path: route.path));
}
