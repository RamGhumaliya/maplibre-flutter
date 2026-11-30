/// The part of MapLibre GL JS used by browser sessions, and its loader.
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// Where the application serves `maplibre-gl.js` and `maplibre-gl.css`,
/// relative to the page's base address.
const _assets = 'maplibre-gl';

@JS('maplibregl')
external JSObject? get _library;

@JS('maplibregl.Map')
extension type JsMap._(JSObject _) implements JSObject {
  external factory JsMap(JSObject options);

  external void on(String event, JSFunction listener);
  external JsLngLat getCenter();
  external double getZoom();
  external double getBearing();
  external double getPitch();
  external void jumpTo(JSObject options);
  external void easeTo(JSObject options);
  external void stop();
  external void setStyle(JSAny style, [JSObject? options]);
  external void resize();
  external void triggerRepaint();
  external void remove();
}

extension type JsLngLat._(JSObject _) implements JSObject {
  external double get lng;
  external double get lat;
}

Future<void>? _loading;

/// Loads MapLibre GL JS once, unless the page already includes it. A failed
/// attempt is retried by the next call.
Future<void> loadMapLibreJs() async {
  if (_library != null) return;
  try {
    await (_loading ??= _load());
  } catch (_) {
    _loading = null;
    rethrow;
  }
}

Future<void> _load() {
  final loaded = Completer<void>();
  web.document.head!.appendChild(
    web.HTMLLinkElement()
      ..rel = 'stylesheet'
      ..href = '$_assets/maplibre-gl.css',
  );
  final script = web.HTMLScriptElement()..src = '$_assets/maplibre-gl.js';
  script.onload = ((web.Event _) => loaded.complete()).toJS;
  script.onerror = ((web.Event _) {
    script.remove();
    loaded.completeError(
      StateError('Could not load MapLibre GL JS from $_assets/'),
    );
  }).toJS;
  web.document.head!.appendChild(script);
  return loaded.future;
}
