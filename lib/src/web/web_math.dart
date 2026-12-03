/// The engine's synchronous maths, used by markers, clusters and polygon
/// editing, for browsers where there is no engine to call. It runs the same
/// Rust projection as native, from the WebAssembly camera.
library;

import 'dart:js_interop';
import 'dart:typed_data';

import '../rust/api/dart_types.dart';
import '../rust/frb_generated.dart';
import 'maplibre_js.dart';

/// Answers the calls that `dart_types.dart` makes into the bridge. Safe to call
/// more than once. The camera must have loaded before the first of them.
void registerWebMapMath() {
  if (!RustLib.instance.initialized) {
    RustLib.initMock(api: _WebMapMath());
  }
}

JSFloat64Array _viewport(MapViewport vp) => Float64List.fromList([
  vp.xMin,
  vp.xMax,
  vp.yMin,
  vp.yMax,
  vp.bearing,
  vp.pitch,
]).toJS;

List<ScreenLocation> _toScreen(
  List<GeoLocation> places,
  double width,
  double height,
  MapViewport vp,
) {
  final screen = jsPlacesToScreen(
    _viewport(vp),
    width,
    height,
    Float64List.fromList([
      for (final place in places) ...[place.latitude, place.longitude],
    ]).toJS,
  ).toDart;
  return [
    for (var i = 0; i < screen.length; i += 2)
      ScreenLocation(x: screen[i], y: screen[i + 1]),
  ];
}

class _WebMapMath implements RustLibApi {
  @override
  ScreenLocation crateApiDartTypesGeoLocationToScreen({
    required GeoLocation that,
    required double height,
    required double width,
    required MapViewport vp,
  }) => _toScreen([that], width, height, vp).single;

  @override
  List<ScreenLocation> crateApiDartTypesGeoLocationPointsToScreen({
    required List<GeoLocation> points,
    required double height,
    required double width,
    required MapViewport vp,
  }) => _toScreen(points, width, height, vp);

  @override
  GeoLocation crateApiDartTypesScreenLocationToGeographical({
    required ScreenLocation that,
    required MapViewport vp,
    required double height,
    required double width,
  }) {
    final place = jsScreenToPlace(
      _viewport(vp),
      width,
      height,
      that.x,
      that.y,
    ).toDart;
    return GeoLocation(latitude: place[0], longitude: place[1]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
    '${invocation.memberName} is not available in browsers',
  );
}
