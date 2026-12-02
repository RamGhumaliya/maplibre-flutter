import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter/src/rust/api/dart_types.dart';
import 'package:maplibre_flutter/src/projection/path_projection.dart';
import 'package:maplibre_flutter/src/web/web_math.dart';

void main() {
  setUpAll(() {
    registerWebMapMath();
    // A second registration must be harmless.
    registerWebMapMath();
  });

  const center = GeoLocation(latitude: 32.08, longitude: 34.78);
  const other = GeoLocation(latitude: 32.1, longitude: 34.82);
  // The box a camera at zoom 11 (512px tiles) shows on an 800 x 600 screen.
  final viewport = () {
    final meters = toMercator(center);
    final half =
        const Offset(800, 600) *
        ((2 * math.pi * mercatorRadius) / (512 * 2048) / 2);
    return MapViewport(
      xMin: meters.dx - half.dx,
      xMax: meters.dx + half.dx,
      yMin: meters.dy - half.dy,
      yMax: meters.dy + half.dy,
      bearing: 35,
      pitch: 45,
    );
  }();

  test('the center projects to the middle of the screen', () {
    final screen = center.toScreen(width: 800, height: 600, vp: viewport);
    expect(screen.x, closeTo(400, 1e-6));
    expect(screen.y, closeTo(300, 1e-6));
  });

  test('screen positions convert back to the same place', () {
    final screen = other.toScreen(width: 800, height: 600, vp: viewport);
    final place = screen.toGeographical(vp: viewport, width: 800, height: 600);
    expect(place.latitude, closeTo(other.latitude, 1e-9));
    expect(place.longitude, closeTo(other.longitude, 1e-9));
  });

  test('many points project like single points', () {
    final all = GeoLocation.pointsToScreen(
      points: [center, other],
      width: 800,
      height: 600,
      vp: viewport,
    );
    expect(all, [
      center.toScreen(width: 800, height: 600, vp: viewport),
      other.toScreen(width: 800, height: 600, vp: viewport),
    ]);
  });

  test('a place behind the camera is far off screen', () {
    final screen = const GeoLocation(
      latitude: -60,
      longitude: -100,
    ).toScreen(width: 800, height: 600, vp: viewport);
    expect(screen.x, -1e7);
    expect(screen.y, -1e7);
  });
}
