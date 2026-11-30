import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre_flutter/src/projection/path_projection.dart';
import 'package:maplibre_flutter/src/rust/api/dart_types.dart';
import 'package:maplibre_flutter/src/web/web_camera.dart';

// The cases of `rust/src/core/camera.rs`, for the browser's copy of the model.
const _size = Size(800, 600);
const _orientations = [(0.0, 0.0), (35.0, 0.0), (0.0, 45.0), (-120.0, 60.0)];

WebCamera _camera({double bearing = 0, double pitch = 0}) => WebCamera(
  center: const GeoLocation(latitude: 10, longitude: 20),
  zoom: 4,
  bearing: bearing,
  pitch: pitch,
);

void _expectSame(Offset actual, Offset expected) {
  expect(actual.dx, closeTo(expected.dx, 1e-5));
  expect(actual.dy, closeTo(expected.dy, 1e-5));
}

void main() {
  test('center round trips', () {
    final center = WebCamera(
      center: const GeoLocation(latitude: 32.08, longitude: 34.78),
      zoom: 5,
    ).center;
    expect(center.latitude, closeTo(32.08, 1e-9));
    expect(center.longitude, closeTo(34.78, 1e-9));
  });

  test('the viewport uses 512px tiles', () {
    final camera = WebCamera(
      center: const GeoLocation(latitude: 0, longitude: 0),
      zoom: 0,
    );
    final viewport = camera.viewport(const Size(512, 512));
    expect(viewport.xMax - viewport.xMin, closeTo(40075016.6856, 1e-3));
    camera.zoom = 1;
    final zoomed = camera.viewport(const Size(512, 512));
    expect((zoomed.xMax - zoomed.xMin) * 2, closeTo(40075016.6856, 1e-3));
  });

  test('a drag keeps the ground under the pointer', () {
    for (final (bearing, pitch) in _orientations) {
      final camera = _camera(bearing: bearing, pitch: pitch);
      const to = Offset(500, 420);
      const delta = Offset(60, -35);
      final grabbed = camera.unproject(to - delta, _size);
      camera.pan(delta, to, _size);
      _expectSame(camera.unproject(to, _size), grabbed);
    }
  });

  test('zoom keeps the anchor fixed and respects the limits', () {
    for (final (bearing, pitch) in _orientations) {
      final camera = _camera(bearing: bearing, pitch: pitch);
      const anchor = Offset(650, 420);
      final before = camera.unproject(anchor, _size);
      camera.zoomTo(5, anchor, _size, min: 0, max: 22);
      expect(camera.zoom, 5);
      _expectSame(camera.unproject(anchor, _size), before);
      camera.zoomTo(30, anchor, _size, min: 0, max: 7);
      expect(camera.zoom, 7);
    }
  });

  test('rotation keeps the anchor fixed and stays within a half turn', () {
    final camera = _camera(bearing: 170, pitch: 30);
    const anchor = Offset(200, 450);
    final before = camera.unproject(anchor, _size);
    camera.rotateBy(25, anchor, _size);
    expect(camera.bearing, closeTo(-165, 1e-9));
    _expectSame(camera.unproject(anchor, _size), before);
  });

  test('pitch is limited', () {
    final camera = _camera()..pitchBy(90);
    expect(camera.pitch, maxPitch);
    camera.pitchBy(-120);
    expect(camera.pitch, 0);
  });

  test('overlays project the center to the screen center', () {
    for (final (bearing, pitch) in _orientations) {
      final camera = _camera(bearing: bearing, pitch: pitch);
      final point = MapLibrePathProjection(
        viewport: camera.viewport(_size),
        size: _size,
      ).projectPoint(camera.center)!;
      _expectSame(point, const Offset(400, 300));
    }
  });
}
