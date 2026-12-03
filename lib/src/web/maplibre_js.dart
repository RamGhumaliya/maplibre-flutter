/// The part of MapLibre GL JS used by browser sessions, and its loader.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:logging/logging.dart';
import 'package:web/web.dart' as web;

/// Where the application serves `maplibre-gl.js`, `maplibre-gl.css` and
/// `mapbox-gl-rtl-text.js`, relative to the page's base address.
const _assets = 'maplibre-gl';

final _log = Logger('MapLibreWeb');

@JS('maplibregl')
external JSObject? get _library;

@JS('maplibregl.getRTLTextPluginStatus')
external String _textPluginStatus();

@JS('maplibregl.setRTLTextPlugin')
external JSPromise<JSAny?> _setTextPlugin(String url, bool lazy);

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
  external void addSource(String id, JSObject source);
  external JsGeoJsonSource? getSource(String id);
  external void addLayer(JSObject layer);
}

extension type JsGeoJsonSource._(JSObject _) implements JSObject {
  external void setData(JSAny data);
}

/// The camera of `rust/camera_web`, loaded with [loadMapLibreJs].
@JS('maplibreCamera.WebCamera')
extension type JsCamera._(JSObject _) implements JSObject {
  external factory JsCamera(double latitude, double longitude, double zoom);

  external double get latitude;
  external double get longitude;
  external double get zoom;
  external set zoom(double value);
  external double get bearing;
  external set bearing(double value);
  external double get pitch;
  external set pitch(double value);
  external void pan(
    double dx,
    double dy,
    double px,
    double py,
    double width,
    double height,
  );
  @JS('zoom_to')
  external void zoomTo(
    double zoom,
    double px,
    double py,
    double width,
    double height,
  );
  @JS('rotate_by')
  external void rotateBy(
    double degrees,
    double px,
    double py,
    double width,
    double height,
  );
  @JS('pitch_by')
  external void pitchBy(double degrees);
  external JSArray<JSNumber> viewport(double width, double height);
  external JSArray<JSNumber> unproject(
    double px,
    double py,
    double width,
    double height,
  );
}

/// `GeoLocation.toScreen` of the shared projection, for `[lat, lng, ...]`.
@JS('maplibreCamera.places_to_screen')
external JSFloat64Array jsPlacesToScreen(
  JSFloat64Array viewport,
  double width,
  double height,
  JSFloat64Array places,
);

@JS('maplibreCamera.screen_to_place')
external JSFloat64Array jsScreenToPlace(
  JSFloat64Array viewport,
  double width,
  double height,
  double x,
  double y,
);

extension type JsLngLat._(JSObject _) implements JSObject {
  external double get lng;
  external double get lat;
}

Future<void>? _loading;

/// Loads MapLibre GL JS once, unless the page already includes it. A failed
/// attempt is retried by the next call.
Future<void> loadMapLibreJs() async {
  if (_library == null) {
    try {
      await (_loading ??= _load());
    } catch (_) {
      _loading = null;
      rethrow;
    }
  }
  try {
    await (_cameraLoading ??= _loadCamera());
  } catch (_) {
    _cameraLoading = null;
    rethrow;
  }
  _supportRightToLeftText();
}

Future<void>? _cameraLoading;

/// Loads the WebAssembly camera, which sits next to MapLibre GL JS. Its
/// JavaScript is an ES module; it is published as `maplibreCamera` so that
/// [JsCamera] can reach it.
Future<void> _loadCamera() async {
  final url = web.URL('$_assets/maplibre_camera_web.js', web.document.baseURI);
  final module = await importModule(url.href.toJS).toDart;
  globalContext['maplibreCamera'] = module;
  final wasm = web.URL(
    '$_assets/maplibre_camera_web_bg.wasm',
    web.document.baseURI,
  );
  await module
      .callMethod<JSPromise<JSAny?>>(
        'default'.toJS,
        {'module_or_path': wasm.href}.jsify(),
      )
      .toDart;
}

/// MapLibre GL JS draws Hebrew and Arabic backwards without its text plugin,
/// which it downloads when a map first shows such text. A page that already
/// configured one keeps it.
void _supportRightToLeftText() {
  if (_textPluginStatus() != 'unavailable') return;
  // Absolute, because MapLibre loads the plugin from a worker.
  final url = web
      .URL('$_assets/mapbox-gl-rtl-text.js', web.document.baseURI)
      .href;
  unawaited(
    _setTextPlugin(url, true).toDart.then<void>(
      (_) {},
      onError: (Object error) =>
          _log.warning('Right to left map text is unavailable', error),
    ),
  );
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
