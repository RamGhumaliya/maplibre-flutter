/// The engine's synchronous maths, used by markers, clusters and polygon
/// editing, for browsers where there is no engine to call.
library;

import 'dart:ui';

import '../projection/path_projection.dart';
import '../rust/api/dart_types.dart';
import '../rust/frb_generated.dart';

/// Screen position of points that cannot be projected, as in `dart_types.rs`.
const _offscreen = ScreenLocation(x: -1e7, y: -1e7);

/// Answers the calls that `dart_types.dart` makes into the bridge. Safe to call
/// more than once.
void registerWebMapMath() {
  if (!RustLib.instance.initialized) {
    RustLib.initMock(api: _WebMapMath());
  }
}

class _WebMapMath implements RustLibApi {
  @override
  ScreenLocation crateApiDartTypesGeoLocationToScreen({
    required GeoLocation that,
    required double height,
    required double width,
    required MapViewport vp,
  }) => _toScreen(that, _projection(vp, width, height));

  @override
  List<ScreenLocation> crateApiDartTypesGeoLocationPointsToScreen({
    required List<GeoLocation> points,
    required double height,
    required double width,
    required MapViewport vp,
  }) {
    final projection = _projection(vp, width, height);
    return [for (final point in points) _toScreen(point, projection)];
  }

  @override
  GeoLocation crateApiDartTypesScreenLocationToGeographical({
    required ScreenLocation that,
    required MapViewport vp,
    required double height,
    required double width,
  }) =>
      _projection(vp, width, height).unprojectPoint(Offset(that.x, that.y)) ??
      fromMercator(Offset((vp.xMin + vp.xMax) / 2, (vp.yMin + vp.yMax) / 2));

  MapLibrePathProjection _projection(
    MapViewport viewport,
    double width,
    double height,
  ) => MapLibrePathProjection(viewport: viewport, size: Size(width, height));

  ScreenLocation _toScreen(
    GeoLocation point,
    MapLibrePathProjection projection,
  ) {
    final screen = projection.projectPoint(point);
    return screen == null
        ? _offscreen
        : ScreenLocation(x: screen.dx, y: screen.dy);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    '${invocation.memberName} is not available in browsers',
  );
}
