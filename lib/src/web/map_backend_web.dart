/// Browser map sessions on MapLibre GL JS, with the functions of
/// `rust/api/maplibre_api.dart`.
///
/// The map is drawn into an element sized in the same physical pixels as a
/// native texture, so zoom levels, viewports and gesture positions match.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show PlatformInt64, PlatformInt64Util;
import 'package:logging/logging.dart';
import 'package:rxdart/rxdart.dart' as rx;
import 'package:web/web.dart' as web;

import '../rust/api/dart_types.dart';
import '../rust/api/maplibre_api.dart' show CreateNewSessionResponse;
import 'maplibre_js.dart';
import 'web_camera.dart';
import 'web_math.dart';

export '../rust/api/maplibre_api.dart' show CreateNewSessionResponse;

final _log = Logger('MapLibreWeb');

const _zoomDuration = 220;
const _flingTau = 0.35;
const _flingMinSpeed = 150.0;
const _flingStopSpeed = 20.0;
const _flingMaxIdleMicros = 80000;
const _osmTiles = 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

final Map<int, _WebSession> _sessions = {};
int _lastSessionId = 0;

/// Whether a position in the browser window is on a session's map.
bool isOverWebMap(double x, double y) => _sessions.values.any((session) {
  final area = session.element.getBoundingClientRect();
  return x >= area.left && x < area.right && y >= area.top && y < area.bottom;
});

/// Moves a session's map into the element of the widget that displays it.
void adoptWebMap(int sessionId, web.HTMLElement frame) =>
    _sessions[sessionId]?.adopt(frame);

Future<CreateNewSessionResponse> createNewMapSession({
  required MapInitConfig config,
}) async {
  registerWebMapMath();
  await loadMapLibreJs();
  final id = ++_lastSessionId;
  _sessions[id] = _WebSession(config);
  return CreateNewSessionResponse(
    sessionId: id,
    textureId: PlatformInt64Util.from(id),
  );
}

Future<void> requestMapRedraw({required int sessionId}) async =>
    _session(sessionId).map.triggerRepaint();

/// The browser owns the map, so there is no native watchdog to feed.
Future<void> markSessionAlive({required int sessionId}) async {}

Future<void> destroySession({required int sessionId}) async =>
    _sessions.remove(sessionId)?.destroy();

Future<void> addSessionLayer({
  required int sessionId,
  required LayerConfig layerConfig,
}) async => _session(sessionId).addLayer(layerConfig);

Future<int> addPointFeatureLayer({
  required int sessionId,
  required List<Point> initialPoints,
}) => _noFeatureLayers();

Future<int> addPolygonFeatureLayer({
  required int sessionId,
  required List<Polygon> initialPolygons,
}) => _noFeatureLayers();

Future<int> addPointToLayer({
  required int sessionId,
  required int layerId,
  required Point point,
}) => _noFeatureLayers();

Future<int> addPolygonToLayer({
  required int sessionId,
  required int layerId,
  required Polygon polygon,
}) => _noFeatureLayers();

Future<bool> removePointFromLayer({
  required int sessionId,
  required int layerId,
  required int index,
}) => _noFeatureLayers();

Future<bool> removePolygonFromLayer({
  required int sessionId,
  required int layerId,
  required int index,
}) => _noFeatureLayers();

Future<Never> _noFeatureLayers() => Future.error(
  UnsupportedError(
    'Feature layers are not available in browsers; use the overlay widgets',
  ),
);

Future<MapViewport?> getMapViewport({required int sessionId}) async =>
    _sessions[sessionId]?.viewport;

Stream<RenderedMapFrame> streamRenderedMapFrames({required int sessionId}) =>
    _session(sessionId).frames.stream;

void handleEventForSession({
  required int sessionId,
  required UserEvent event,
}) => _sessions[sessionId]?.handle(event);

Future<PlatformInt64> resizeSession({
  required int sessionId,
  required MapSize newSize,
}) async {
  _session(sessionId).resize(newSize);
  return PlatformInt64Util.from(sessionId);
}

_WebSession _session(int sessionId) =>
    _sessions[sessionId] ?? (throw StateError('Session $sessionId not found'));

class _WebSession {
  _WebSession(MapInitConfig config)
    : _size = config.mapSize,
      // API zoom levels use 256px tiles, MapLibre uses 512px tiles.
      _minZoom = config.minZoom - 1,
      _maxZoom = math.max(config.maxZoom, config.minZoom) - 1,
      _background = _cssColor(config.backgroundColor) {
    _applySize();
    // MapLibre measures its element, so keep it in the page, out of sight,
    // until a widget adopts it.
    element.style
      ..position = 'fixed'
      ..left = '-100000px'
      ..top = '0';
    web.document.body!.appendChild(element);
    final camera = WebCamera(
      center: config.latlon,
      zoom: (config.zoomLevel - 1).clamp(_minZoom, _maxZoom),
    );
    map = JsMap(
      {
            'container': element,
            'style': _style(),
            'center': [camera.center.longitude, camera.center.latitude],
            'zoom': camera.zoom,
            'minZoom': _minZoom,
            'maxZoom': _maxZoom,
            'maxPitch': maxPitch,
            // Flutter delivers the gestures.
            'interactive': false,
            // MapLibre would also measure the element while it is hidden.
            'trackResize': false,
            'pixelRatio': 1,
            'antialias': config.enableMultisampling,
          }.jsify()!
          as JSObject,
    );
    map.on('render', ((JSAny? _) => _publish()).toJS);
    map.on(
      'error',
      ((JSAny? error) => _log.warning('Map error', error.dartify())).toJS,
    );
    map.on(
      'moveend',
      ((JSAny? _) {
        _zoomTarget = null;
        _destination = null;
      }).toJS,
    );
    _observer = web.ResizeObserver(((JSAny? _, JSAny? _) => _fit()).toJS)
      ..observe(element);
  }

  final web.HTMLDivElement element = web.HTMLDivElement();
  late final JsMap map;
  late final web.ResizeObserver _observer;
  final frames = rx.BehaviorSubject<RenderedMapFrame>();
  MapSize _size;
  final double _minZoom, _maxZoom;
  final String _background;
  BigInt _sequence = BigInt.zero;
  double? _zoomTarget;

  /// Where the running camera animation ends.
  WebCamera? _destination;

  /// The element size the map was last matched to.
  Size? _fitted;
  bool _destroyed = false;

  Offset _velocity = Offset.zero;
  int? _lastDragMicros;

  Size get _screen => Size(_size.width.toDouble(), _size.height.toDouble());

  WebCamera get _camera {
    final center = map.getCenter();
    return WebCamera(
      center: GeoLocation(latitude: center.lat, longitude: center.lng),
      zoom: map.getZoom(),
      bearing: map.getBearing(),
      pitch: map.getPitch(),
    );
  }

  MapViewport get viewport => _camera.viewport(_screen);

  void _publish() {
    if (_destroyed) return;
    _sequence += BigInt.one;
    frames.add(
      RenderedMapFrame(sequence: _sequence, viewport: viewport, mapSize: _size),
    );
  }

  void _applySize() {
    element.style
      ..width = '${_size.width}px'
      ..height = '${_size.height}px'
      // Physical pixels, shown at their size in logical pixels.
      ..transformOrigin = '0 0'
      ..transform = 'scale(${1 / web.window.devicePixelRatio})';
  }

  void adopt(web.HTMLElement frame) {
    element.style
      ..position = 'absolute'
      ..left = '0'
      ..top = '0';
    frame.appendChild(element);
    map.triggerRepaint();
  }

  void resize(MapSize size) {
    _size = size;
    _applySize();
    _fit();
  }

  /// Matches the map to its element. A hidden element measures as empty, which
  /// MapLibre would replace with a default size that stretches the picture, so
  /// wait until it is shown.
  void _fit() {
    if (_destroyed) return;
    final size = Size(
      element.clientWidth.toDouble(),
      element.clientHeight.toDouble(),
    );
    if (size.isEmpty || size == _fitted) return;
    _fitted = size;
    // A MapLibre camera animation restores the size it started with, so finish
    // it before resizing.
    final destination = _destination;
    _stopAnimation();
    map.resize();
    if (destination != null) _jump(destination);
  }

  JSAny _style([Map<String, Object?>? raster]) => {
    'version': 8,
    'sources': {'raster-base': ?raster},
    'layers': [
      {
        'id': 'background',
        'type': 'background',
        'paint': {'background-color': _background},
      },
      if (raster != null)
        {'id': 'raster-base', 'type': 'raster', 'source': 'raster-base'},
    ],
  }.jsify()!;

  void addLayer(LayerConfig layer) {
    switch (layer) {
      case LayerConfig_Osm():
        _setStyle(
          _style({
            'type': 'raster',
            'tiles': [_osmTiles],
            'tileSize': 256,
            'maxzoom': 19,
            'attribution': '© OpenStreetMap contributors',
          }),
        );
      case LayerConfig_RasterTiles(:final urlTemplate, :final attribution):
        _setStyle(
          _style({
            'type': 'raster',
            'tiles': [urlTemplate],
            'tileSize': 256,
            'maxzoom': 22,
            'attribution': ?attribution,
          }),
        );
      case LayerConfig_VectorTiles(:final styleJson):
        // A style document, or the http(s) URL of one.
        final style = styleJson.trim();
        _setStyle(
          style.startsWith('http://') || style.startsWith('https://')
              ? style.toJS
              : (jsonDecode(style) as Object).jsify()!,
        );
      case LayerConfig_PolygonLayer() || LayerConfig_PointLayer():
        throw UnsupportedError(
          'Feature layers are not available in browsers; use the overlay widgets',
        );
      case LayerConfig_WidgetLayer():
        break;
    }
  }

  /// Replace the whole style, so no earlier sources remain underneath.
  void _setStyle(JSAny style) =>
      map.setStyle(style, {'diff': false}.jsify()! as JSObject);

  void handle(UserEvent event) {
    switch (event) {
      case UserEvent_ButtonPressed(field0: MouseButton.left, :final field1):
        _stopAnimation();
        _velocity = Offset.zero;
        _lastDragMicros = _micros(field1);
      case UserEvent_Drag(
        field0: MouseButton.left,
        :final field1,
        :final field2,
      ):
        _stopAnimation();
        final delta = Offset(field1.dx, field1.dy);
        _trackDrag(delta, _micros(field2));
        final point = field2.screenPointerPosition;
        _jump(_camera..pan(delta, Offset(point.x, point.y), _screen));
      case UserEvent_ButtonReleased(field0: MouseButton.left, :final field1) ||
          UserEvent_DragEnded(field0: MouseButton.left, :final field1):
        _releaseDrag(_micros(field1));
      case UserEvent_Rotate(:final field0, :final field1):
        _stopAnimation();
        _jump(_camera..rotateBy(field0, Offset(field1.x, field1.y), _screen));
      case UserEvent_Pitch(:final field0):
        _stopAnimation();
        _jump(_camera..pitchBy(field0));
      case UserEvent_ZoomAnimated(:final field0, :final field1):
        _requestZoom(field0, Offset(field1.x, field1.y));
      case UserEvent_ZoomImmediate(:final field0, :final field1):
        if (field0.isFinite && field0 > 0) {
          _stopAnimation();
          final camera = _camera;
          _jump(
            camera..zoomTo(
              camera.zoom - _log2(field0),
              Offset(field1.x, field1.y),
              _screen,
              min: _minZoom,
              max: _maxZoom,
            ),
          );
        }
      case UserEvent_Scroll(:final field0, :final field1):
        final point = field1.screenPointerPosition;
        _requestZoom(
          math.pow(0.9, field0).toDouble(),
          Offset(point.x, point.y),
        );
      case UserEvent_DoubleClick(field0: MouseButton.left, :final field1):
        final point = field1.screenPointerPosition;
        _requestZoom(0.5, Offset(point.x, point.y));
      case UserEvent_CameraMove(
        :final center,
        :final zoom,
        :final durationMillis,
      ):
        if (!zoom.isFinite) return;
        _stopAnimation();
        final target = WebCamera(
          center: center,
          zoom: (zoom - 1).clamp(_minZoom, _maxZoom),
          bearing: map.getBearing(),
          pitch: map.getPitch(),
        );
        if (durationMillis == 0) {
          _jump(target);
        } else {
          _zoomTarget = target.zoom;
          _ease(target, durationMillis);
        }
      default:
        break;
    }
  }

  void _jump(WebCamera camera) =>
      map.jumpTo(_options(camera).jsify()! as JSObject);

  void _ease(WebCamera camera, int millis) {
    map.easeTo(
      {..._options(camera), 'duration': millis, 'essential': true}.jsify()!
          as JSObject,
    );
    _destination = camera;
  }

  Map<String, Object> _options(WebCamera camera) => {
    'center': [camera.center.longitude, camera.center.latitude],
    'zoom': camera.zoom,
    'bearing': camera.bearing,
    'pitch': camera.pitch,
  };

  void _stopAnimation() {
    _zoomTarget = null;
    _destination = null;
    map.stop();
  }

  /// Eases toward a zoom level around a screen position.
  void _requestZoom(double factor, Offset anchor) {
    if (!factor.isFinite || factor <= 0) return;
    final camera = _camera;
    final zoom = ((_zoomTarget ?? camera.zoom) - _log2(factor)).clamp(
      _minZoom,
      _maxZoom,
    );
    _stopAnimation();
    final ground = camera.unproject(anchor, _screen);
    final around = WebCamera.locationOf(ground);
    _zoomTarget = zoom;
    map.easeTo(
      {
            'zoom': zoom,
            'around': [around.longitude, around.latitude],
            'duration': _zoomDuration,
            'essential': true,
          }.jsify()!
          as JSObject,
    );
  }

  void _trackDrag(Offset delta, int micros) {
    final last = _lastDragMicros;
    if (last != null && micros > last && micros - last < _flingMaxIdleMicros) {
      final velocity = delta / ((micros - last) / 1e6);
      // Blend with the previous estimate to ride out uneven event spacing.
      _velocity = (_velocity + velocity) / 2;
    } else {
      _velocity = Offset.zero;
    }
    _lastDragMicros = micros == 0 ? null : micros;
  }

  void _releaseDrag(int micros) {
    final last = _lastDragMicros;
    final recent =
        last != null && micros >= last && micros - last < _flingMaxIdleMicros;
    final velocity = _velocity;
    _velocity = Offset.zero;
    _lastDragMicros = null;
    final speed = velocity.distance;
    if (!recent || speed < _flingMinSpeed) return;
    final seconds = (_flingTau * math.log(speed / _flingStopSpeed)).clamp(
      0.15,
      1.2,
    );
    final factor = _flingTau * (1 - math.exp(-seconds / _flingTau));
    final target = _camera
      ..pan(velocity * factor, _screen.center(Offset.zero), _screen);
    _ease(target, (seconds * 1000).round());
  }

  void destroy() {
    _destroyed = true;
    _observer.disconnect();
    map.remove();
    element.remove();
    unawaited(frames.close());
  }
}

int _micros(MouseEvent event) => event.timestampMicros.toInt();

double _log2(double value) => math.log(value) / math.ln2;

String _cssColor(MapLibreColor color) =>
    'rgba(${(color.r * 255).round()}, ${(color.g * 255).round()}, '
    '${(color.b * 255).round()}, ${color.a})';
