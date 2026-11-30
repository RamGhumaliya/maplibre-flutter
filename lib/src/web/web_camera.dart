/// The camera model of `rust/src/core/camera.rs`, so browser sessions move and
/// report their viewport exactly as native sessions do.
library;

import 'dart:math' as math;
import 'dart:ui';

import '../projection/path_projection.dart';
import '../rust/api/dart_types.dart';

/// Edge length of a MapLibre world tile at zoom 0, in pixels.
const _tileSize = 512.0;
const _circumference = 2 * math.pi * mercatorRadius;
const _latitudeLimit = 85.0511;
const maxPitch = 60.0;

/// Zoom here follows MapLibre's 512px tiles, one below the 256px zoom of the
/// public API.
class WebCamera {
  WebCamera({
    required GeoLocation center,
    required this.zoom,
    this.bearing = 0,
    this.pitch = 0,
  }) : _meters = _clampMeters(
         toMercator(
           GeoLocation(
             latitude: center.latitude.clamp(-_latitudeLimit, _latitudeLimit),
             longitude: center.longitude,
           ),
         ),
       );

  /// Web Mercator position of the screen center.
  Offset _meters;
  double zoom;

  /// Degrees clockwise from north, in `(-180, 180]`.
  double bearing;

  /// Degrees of tilt away from straight down.
  double pitch;

  GeoLocation get center => fromMercator(_meters);

  /// The location of a Web Mercator position, such as one from [unproject].
  static GeoLocation locationOf(Offset meters) => fromMercator(meters);

  static Offset _clampMeters(Offset meters) => Offset(
    meters.dx.clamp(-_circumference / 2, _circumference / 2),
    meters.dy.clamp(-_circumference / 2, _circumference / 2),
  );

  double get _metersPerPixel =>
      _circumference / (_tileSize * math.pow(2, zoom));

  /// The flat Web Mercator box around the center at the current scale.
  MapViewport viewport(Size size) {
    final half = Offset(size.width, size.height) * (_metersPerPixel / 2);
    return MapViewport(
      xMin: _meters.dx - half.dx,
      xMax: _meters.dx + half.dx,
      yMin: _meters.dy - half.dy,
      yMax: _meters.dy + half.dy,
      bearing: bearing,
      pitch: pitch,
    );
  }

  /// Mercator meters on the ground under a screen position.
  Offset unproject(Offset point, Size size) {
    final projection = MapLibrePathProjection(
      viewport: viewport(size),
      size: size,
    );
    return _meters + projection.groundOffset(point) * _metersPerPixel;
  }

  /// Moves the map so the ground point that was under `point - delta` ends up
  /// under `point`.
  void pan(Offset delta, Offset point, Size size) {
    final before = unproject(point - delta, size);
    final after = unproject(point, size);
    _meters = _clampMeters(_meters + before - after);
  }

  /// Changes the zoom while keeping the ground under [anchor] fixed.
  void zoomTo(
    double value,
    Offset anchor,
    Size size, {
    required double min,
    required double max,
  }) => _keeping(anchor, size, () => zoom = value.clamp(min, max));

  /// Rotates clockwise about the ground point under [anchor].
  void rotateBy(double degrees, Offset anchor, Size size) =>
      _keeping(anchor, size, () {
        var value = (bearing + degrees).remainder(360);
        if (value > 180) {
          value -= 360;
        } else if (value <= -180) {
          value += 360;
        }
        bearing = value;
      });

  void pitchBy(double degrees) =>
      pitch = (pitch + degrees).clamp(0, maxPitch).toDouble();

  void _keeping(Offset anchor, Size size, void Function() change) {
    final ground = unproject(anchor, size);
    change();
    _meters = _clampMeters(_meters + ground - unproject(anchor, size));
  }
}
