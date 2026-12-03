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
  _sessions[id] = _WebSession(id, config);
  return CreateNewSessionResponse(
    sessionId: id,
    textureId: PlatformInt64Util.from(id),
  );
}

/// Browser frames carry their texture ID too; the surface is keyed by it.
Future<CreateNewSessionResponse> createSynchronizedMapSession({
  required MapInitConfig config,
}) => createNewMapSession(config: config);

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
}) async {
  return _session(sessionId).addGeoLayer(_GeoKind.point, [
    for (final point in initialPoints) _pointFeature(point),
  ]);
}

Future<int> addPolygonFeatureLayer({
  required int sessionId,
  required List<Polygon> initialPolygons,
}) async {
  return _session(sessionId).addGeoLayer(_GeoKind.polygon, [
    for (final polygon in initialPolygons) _polygonFeature(polygon),
  ]);
}

Future<int> addPointToLayer({
  required int sessionId,
  required int layerId,
  required Point point,
}) async => _session(
  sessionId,
).addGeoFeature(layerId, _GeoKind.point, _pointFeature(point));

Future<int> addPolygonToLayer({
  required int sessionId,
  required int layerId,
  required Polygon polygon,
}) async => _session(
  sessionId,
).addGeoFeature(layerId, _GeoKind.polygon, _polygonFeature(polygon));

/// Replaces a polygon layer's whole ordered collection in one update. Feature
/// ids continue where the layer left off, so old ids stay invalid.
Future<void> replacePolygonLayer({
  required int sessionId,
  required int layerId,
  required List<Polygon> polygons,
}) async => _session(sessionId).replaceGeoFeatures(layerId, _GeoKind.polygon, [
  for (final polygon in polygons) _polygonFeature(polygon),
]);

Future<bool> removePointFromLayer({
  required int sessionId,
  required int layerId,
  required int index,
}) async =>
    _session(sessionId).removeGeoFeature(layerId, _GeoKind.point, index);

Future<bool> removePolygonFromLayer({
  required int sessionId,
  required int layerId,
  required int index,
}) async =>
    _session(sessionId).removeGeoFeature(layerId, _GeoKind.polygon, index);

enum _GeoKind { point, polygon }

/// Same drawing as the native renderer: polygons are a fill with an outline,
/// points are circles with the style size as their diameter.
Map<String, Object>? _polygonFeature(Polygon polygon) {
  if (polygon.points.length < 3) return null;
  final ring = [
    for (final p in polygon.points) [p.longitude, p.latitude],
  ];
  return {
    'type': 'Feature',
    'geometry': {
      'type': 'Polygon',
      'coordinates': [
        [...ring, ring.first],
      ],
    },
    'properties': {
      'fill': _cssColor(polygon.style.fillColor),
      'stroke': _cssColor(polygon.style.strokeColor),
      'stroke_width': polygon.style.strokeWidth,
    },
  };
}

Map<String, Object> _pointFeature(Point point) => {
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [point.coordinate.longitude, point.coordinate.latitude],
  },
  'properties': {
    'color': _cssColor(point.style.fillColor),
    'size': point.style.size,
  },
};

List<Map<String, Object>> _geoStyleLayers(String source, _GeoKind kind) =>
    switch (kind) {
      _GeoKind.polygon => [
        {
          'id': '$source-fill',
          'type': 'fill',
          'source': source,
          'paint': {
            'fill-color': [
              'to-color',
              ['get', 'fill'],
            ],
          },
        },
        {
          'id': '$source-line',
          'type': 'line',
          'source': source,
          'layout': {'line-join': 'round'},
          'paint': {
            'line-color': [
              'to-color',
              ['get', 'stroke'],
            ],
            'line-width': [
              'to-number',
              ['get', 'stroke_width'],
            ],
          },
        },
      ],
      _GeoKind.point => [
        {
          'id': '$source-circle',
          'type': 'circle',
          'source': source,
          'paint': {
            'circle-color': [
              'to-color',
              ['get', 'color'],
            ],
            'circle-radius': [
              '/',
              [
                'to-number',
                ['get', 'size'],
              ],
              2,
            ],
          },
        },
      ],
    };

class _GeoLayer {
  _GeoLayer(this.kind);

  final _GeoKind kind;
  final features = <int, Map<String, Object>>{};
  var nextId = 0;

  /// Adds features in order. One that cannot be drawn still takes an id, as on
  /// native.
  void append(List<Map<String, Object>?> added) {
    for (final feature in added) {
      final id = nextId++;
      if (feature != null) features[id] = feature;
    }
  }
}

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
  _WebSession(this.id, MapInitConfig config)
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
          }.jsify()!
          as JSObject,
    );
    map.on('render', ((JSAny? _) => _publish()).toJS);
    map.on(
      'style.load',
      ((JSAny? _) {
        _styleReady = true;
        _syncGeoLayers();
      }).toJS,
    );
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

  /// The session id, which web frames use as their texture id.
  final int id;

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
      RenderedMapFrame(
        sequence: _sequence,
        viewport: viewport,
        mapSize: _size,
        textureId: PlatformInt64Util.from(id),
      ),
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
      case LayerConfig_PolygonLayer(:final features):
        addGeoLayer(_GeoKind.polygon, [
          for (final polygon in features) _polygonFeature(polygon),
        ]);
      case LayerConfig_PointLayer(:final features):
        addGeoLayer(_GeoKind.point, [
          for (final point in features) _pointFeature(point),
        ]);
      case LayerConfig_WidgetLayer():
        break;
    }
  }

  /// Replace the whole style, so no earlier sources remain underneath. The
  /// feature layers are drawn again once the new style has loaded.
  void _setStyle(JSAny style) {
    _styleReady = false;
    map.setStyle(style, {'diff': false}.jsify()! as JSObject);
  }

  final _geoLayers = <int, _GeoLayer>{};
  var _lastGeoLayer = 0;
  var _styleReady = false;

  /// Creates a layer holding [initial], numbered in order, and draws it once.
  int addGeoLayer(_GeoKind kind, List<Map<String, Object>?> initial) {
    final id = ++_lastGeoLayer;
    final layer = _geoLayers[id] = _GeoLayer(kind);
    layer.append(initial);
    _syncGeoLayer(id);
    return id;
  }

  /// Returns the feature's id; a feature that cannot be drawn still gets one,
  /// as on native.
  int addGeoFeature(int layerId, _GeoKind kind, Map<String, Object>? feature) {
    final layer =
        _geoLayers[layerId] ?? (throw StateError('Layer $layerId not found'));
    if (layer.kind != kind) throw StateError('Layer $layerId type mismatch');
    final id = layer.nextId++;
    if (feature != null) layer.features[id] = feature;
    _syncGeoLayer(layerId);
    return id;
  }

  void replaceGeoFeatures(
    int layerId,
    _GeoKind kind,
    List<Map<String, Object>?> features,
  ) {
    final layer =
        _geoLayers[layerId] ?? (throw StateError('Layer $layerId not found'));
    if (layer.kind != kind) throw StateError('Layer $layerId type mismatch');
    layer.features.clear();
    layer.append(features);
    _syncGeoLayer(layerId);
  }

  bool removeGeoFeature(int layerId, _GeoKind kind, int featureId) {
    final layer =
        _geoLayers[layerId] ?? (throw StateError('Layer $layerId not found'));
    if (layer.kind != kind) throw StateError('Layer $layerId type mismatch');
    if (layer.features.remove(featureId) == null) return false;
    _syncGeoLayer(layerId);
    return true;
  }

  /// Draws a feature layer's current features, creating its source and style
  /// layers on first use.
  void _syncGeoLayer(int id) {
    if (!_styleReady) return;
    final layer = _geoLayers[id]!;
    final source = 'geo-$id';
    final data = {
      'type': 'FeatureCollection',
      'features': layer.features.values.toList(),
    }.jsify()!;
    final existing = map.getSource(source);
    if (existing != null) {
      existing.setData(data);
      return;
    }
    map.addSource(
      source,
      {'type': 'geojson', 'data': data}.jsify()! as JSObject,
    );
    for (final style in _geoStyleLayers(source, layer.kind)) {
      map.addLayer(style.jsify()! as JSObject);
    }
  }

  void _syncGeoLayers() => _geoLayers.keys.forEach(_syncGeoLayer);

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
