import 'dart:js_interop';

import 'package:web/web.dart' as web;

final class CameraFullscreen {
  CameraFullscreen(this._onExit);

  final void Function() _onExit;
  final _document = web.document;
  web.Element? _element;
  JSFunction? _listener;
  bool _requested = false;
  bool _entering = false;

  Future<void> enter() async {
    _requested = true;
    final element = _document.documentElement;
    if (element == null ||
        _entering ||
        _document.fullscreenEnabled != true ||
        _document.fullscreenElement != null) {
      return;
    }
    _entering = true;
    _element = element;
    final listener = ((web.Event _) {
      if (_document.fullscreenElement == element) return;
      _stopListening();
      _requested = false;
      _onExit();
    }).toJS;
    _listener = listener;
    _document.addEventListener('fullscreenchange', listener);
    try {
      await element.requestFullscreen().toDart;
    } catch (_) {
      // Embedded browsers may decline. The camera still fills the app.
      _stopListening();
    } finally {
      _entering = false;
      if (!_requested) await exit();
    }
  }

  Future<void> exit() async {
    _requested = false;
    if (_entering) return;
    final element = _element;
    _stopListening();
    if (element == null || _document.fullscreenElement != element) return;
    try {
      await _document.exitFullscreen().toDart;
    } catch (_) {
      // The browser may already be leaving full screen.
    }
  }

  void _stopListening() {
    if (_listener case final listener?) {
      _document.removeEventListener('fullscreenchange', listener);
    }
    _listener = null;
    _element = null;
  }
}
