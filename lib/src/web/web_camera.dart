/// The camera of `rust/camera`, the model the native renderer uses, running in
/// the browser as WebAssembly, so browser sessions move and report their
/// viewport exactly as native sessions do.
library;

import 'dart:js_interop';
import 'dart:ui';

import '../projection/path_projection.dart';
import '../rust/api/dart_types.dart';
import 'maplibre_js.dart';

const maxPitch = 60.0;

/// Zoom here follows MapLibre's 512px tiles, one below the 256px zoom of the
/// public API. [loadMapLibreJs] must have completed before one is made.
class WebCamera {
  WebCamera({
    required GeoLocation center,
    required double zoom,
    double bearing = 0,
    double pitch = 0,
  }) : _camera = JsCamera(center.latitude, center.longitude, zoom) {
    _camera
      ..bearing = bearing
      ..pitch = pitch;
  }

  final JsCamera _camera;

  double get zoom => _camera.zoom;
  set zoom(double value) => _camera.zoom = value;

  /// Degrees clockwise from north, in `(-180, 180]`.
  double get bearing => _camera.bearing;

  /// Degrees of tilt away from straight down.
  double get pitch => _camera.pitch;

  GeoLocation get center =>
      GeoLocation(latitude: _camera.latitude, longitude: _camera.longitude);

  /// The location of a Web Mercator position, such as one from [unproject].
  static GeoLocation locationOf(Offset meters) => fromMercator(meters);

  /// The flat Web Mercator box around the center at the current scale.
  MapViewport viewport(Size size) {
    final box = [
      for (final v in _camera.viewport(size.width, size.height).toDart)
        v.toDartDouble,
    ];
    return MapViewport(
      xMin: box[0],
      xMax: box[1],
      yMin: box[2],
      yMax: box[3],
      bearing: box[4],
      pitch: box[5],
    );
  }

  /// Mercator meters on the ground under a screen position.
  Offset unproject(Offset point, Size size) {
    final meters = [
      for (final v
          in _camera
              .unproject(point.dx, point.dy, size.width, size.height)
              .toDart)
        v.toDartDouble,
    ];
    return Offset(meters[0], meters[1]);
  }

  /// Moves the map so the ground point that was under `point - delta` ends up
  /// under `point`.
  void pan(Offset delta, Offset point, Size size) => _camera.pan(
    delta.dx,
    delta.dy,
    point.dx,
    point.dy,
    size.width,
    size.height,
  );

  /// Changes the zoom while keeping the ground under [anchor] fixed.
  void zoomTo(
    double value,
    Offset anchor,
    Size size, {
    required double min,
    required double max,
  }) => _camera.zoomTo(
    value.clamp(min, max),
    anchor.dx,
    anchor.dy,
    size.width,
    size.height,
  );

  /// Rotates clockwise about the ground point under [anchor].
  void rotateBy(double degrees, Offset anchor, Size size) =>
      _camera.rotateBy(degrees, anchor.dx, anchor.dy, size.width, size.height);

  void pitchBy(double degrees) => _camera.pitchBy(degrees);
}
