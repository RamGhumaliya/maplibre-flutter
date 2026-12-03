import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

import 'map_backend_web.dart';

const _viewType = 'maplibre-flutter-map';

bool _registered = false;

/// A browser session's texture id is its session id.
Widget buildMapSurface(int textureId) {
  if (!_registered) {
    // A right drag rotates and tilts the map, so keep the browser's context
    // menu away from it.
    web.document.addEventListener(
      'contextmenu',
      ((web.MouseEvent event) {
        if (isOverWebMap(event.clientX.toDouble(), event.clientY.toDouble())) {
          event.preventDefault();
        }
      }).toJS,
      true.toJS,
    );
    _registered = ui_web.platformViewRegistry.registerViewFactory(_viewType, (
      int viewId, {
      Object? params,
    }) {
      final frame = web.HTMLDivElement();
      frame.style
        ..width = '100%'
        ..height = '100%'
        ..overflow = 'hidden'
        // Gestures belong to the Flutter widgets above the map.
        ..pointerEvents = 'none';
      if (params case final int sessionId) {
        adoptWebMap(sessionId, frame);
      }
      return frame;
    });
  }
  return HtmlElementView(
    key: ValueKey(textureId),
    viewType: _viewType,
    creationParams: textureId,
    hitTestBehavior: PlatformViewHitTestBehavior.transparent,
  );
}
