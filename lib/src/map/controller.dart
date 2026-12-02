import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show EdgeInsets, Size;
import 'package:maplibre_flutter/src/rust/api/dart_types.dart';
import 'package:maplibre_flutter/src/rust/api/maplibre_api.dart' as rlib;
import 'package:maplibre_flutter/src/layer/controller.dart';
import 'package:logging/logging.dart';

import "package:rxdart/rxdart.dart" as rx;

import 'camera.dart';

final _log = Logger('MapLibreMapController');

/// State of a MapLibre map instance
enum MapLibreMapState {
  /// Map is being initialized
  initializing,

  /// Map is ready and rendering
  ready,

  /// Map encountered an error
  error,

  /// Map has been stopped/destroyed
  stopped,
}

/// Controller for managing a MapLibre map instance
class MapLibreMapController {
  MapSize _size;
  MapSize _requestedSize;
  MapSize get size => _size;
  final MapInitConfig config;

  late final LayerController layerController;

  final List<LayerConfig> layers;

  final int sessionId;
  final rx.BehaviorSubject<MapLibreMapState> _stateBroadcast;
  // Notify custom overlays in the same Dart turn as the texture ID change.
  final _renderedCamera = rx.BehaviorSubject<MapLibreCamera>(sync: true);
  StreamSubscription<RenderedMapFrame>? _renderedFrameSub;
  BigInt _lastRenderedFrameSequence = BigInt.zero;
  Future<void> _eventQueue = Future<void>.value();
  int _queuedOperations = 0;
  bool _running = false;
  int _cameraOperation = 0;
  final ValueNotifier<int?> _textureId = ValueNotifier<int?>(null);

  MapLibreMapController._({
    required MapSize size,
    required this.config,
    required this.layers,
    required this.sessionId,
    required rx.BehaviorSubject<MapLibreMapState> stateBroadcast,
  }) : _size = size,
       _requestedSize = config.mapSize,
       _stateBroadcast = stateBroadcast {
    layerController = LayerController(sessionId: sessionId, layers: layers);
  }

  /// Stream of map state changes
  Stream<MapLibreMapState> get stateStream => _stateBroadcast.stream;

  /// Current map state
  MapLibreMapState get currentState => _stateBroadcast.value;

  /// Viewports paired with the current [textureId].
  Stream<MapViewport> get renderedViewportStream =>
      renderedCameraStream.map((camera) => camera.viewport);

  /// Camera geometry paired with the texture size at render time.
  Stream<MapLibreCamera> get renderedCameraStream => _renderedCamera.stream;

  /// The latest completed frame, or null before the first frame is rendered.
  MapLibreCamera? get renderedCamera => _renderedCamera.valueOrNull;

  /// Texture ID for rendering (null until the first frame is ready).
  /// This can change with each frame; use [textureIdListenable] to follow it.
  int? get textureId => _textureId.value;

  ValueListenable<int?> get textureIdListenable => _textureId;

  /// Whether the map is currently running
  bool get isRunning => _running;

  /// Create a new MapLibre map controller
  static Future<(MapLibreMapController?, String?)> create({
    required MapSize size,
    required MapInitConfig config,
    List<LayerConfig> layers = const [LayerConfig.osm()],
  }) async {
    try {
      // Create the map instance
      final newSessionResp = await rlib.createSynchronizedMapSession(
        config: config,
      );

      // Create state broadcast
      final stateBroadcast = rx.BehaviorSubject<MapLibreMapState>.seeded(
        MapLibreMapState.initializing,
      );

      final controller = MapLibreMapController._(
        size: size,
        config: config,
        layers: layers,
        sessionId: newSessionResp.sessionId,
        stateBroadcast: stateBroadcast,
      );

      for (final layer in layers) {
        await controller.layerController.addLayer(layer);
      }

      controller._running = true;
      controller._startRenderedFrameStream();

      await rlib.requestMapRedraw(sessionId: controller.sessionId);

      // Start session keep-alive task
      controller._startKeepAliveTask();

      // Set state to ready
      controller._stateBroadcast.add(MapLibreMapState.ready);

      return (controller, null);
    } catch (e) {
      _log.severe('Error creating MapLibre map', e);
      return (null, e.toString());
    }
  }

  void _startRenderedFrameStream() {
    _renderedFrameSub = rlib
        .streamRenderedMapFrames(sessionId: sessionId)
        .listen(
          (frame) {
            if (!_running || frame.sequence <= _lastRenderedFrameSequence) {
              return;
            }
            _lastRenderedFrameSequence = frame.sequence;
            _size = frame.mapSize;
            layerController.updateViewport(frame.viewport, frame.mapSize);
            _textureId.value = frame.textureId;
            _renderedCamera.add(
              MapLibreCamera(
                viewport: frame.viewport,
                size: Size(
                  frame.mapSize.width.toDouble(),
                  frame.mapSize.height.toDouble(),
                ),
              ),
            );
          },
          onError: (Object error, StackTrace stackTrace) {
            if (_running) {
              _log.warning('Rendered-frame stream failed', error, stackTrace);
            }
          },
        );
  }

  /// Start the session keep-alive task
  void _startKeepAliveTask() {
    Future.microtask(() async {
      while (_running) {
        try {
          // Ping Rust side to announce we still want the stream
          await rlib.markSessionAlive(sessionId: sessionId);
          await Future.delayed(const Duration(seconds: 1));
        } catch (e) {
          _log.severe('Error in keep-alive task', e);
          if (_running) {
            _stateBroadcast.add(MapLibreMapState.error);
          }
          break;
        }
      }
    });
  }

  /// Handle user events from the map widget
  Future<void> handleEvent(UserEvent event) {
    if (!_running) return Future<void>.value();
    switch (event) {
      case UserEvent_ButtonPressed() ||
          UserEvent_DragStarted() ||
          UserEvent_Drag():
        cancelCameraMove();
      default:
        break;
    }

    // Pointer motion only sends to the map thread. Send it immediately unless
    // a resize is in flight, when events must keep their order with the resize.
    if (_queuedOperations == 0) {
      _sendEvent(event);
      return Future<void>.value();
    }

    _queuedOperations++;
    final next = _eventQueue.then((_) => _sendEvent(event));
    _eventQueue = next.whenComplete(() => _queuedOperations--);
    return _eventQueue;
  }

  void _sendEvent(UserEvent event) {
    if (!_running) return;
    try {
      rlib.handleEventForSession(sessionId: sessionId, event: event);
    } catch (e) {
      _log.warning('Error handling event', e);
    }
  }

  Future<void> requestRedraw() async {
    await rlib.requestMapRedraw(sessionId: sessionId);
  }

  /// Get the current map viewport
  Future<MapViewport?> getViewport() async {
    return rlib.getMapViewport(sessionId: sessionId);
  }

  /// Set the map viewport
  Future<void> setViewport(MapViewport viewport) async {
    final widthMeters = viewport.xMax - viewport.xMin;
    if (!_running ||
        widthMeters <= 0 ||
        _size.width == 0 ||
        _size.height == 0) {
      return;
    }
    final camera = MapLibreCamera(
      viewport: viewport,
      size: Size(_size.width.toDouble(), _size.height.toDouble()),
    );
    await moveCamera(center: camera.center, zoom: camera.zoom);
  }

  /// Animates to a bounds fit using the latest completed frame.
  /// [padding] is in physical pixels. Returns false if no frame is available,
  /// the input is invalid, or the camera move was superseded.
  Future<bool> fitBounds(
    MapLibreBounds bounds, {
    EdgeInsets padding = EdgeInsets.zero,
    GeoLocation? center,
    double? maxZoom,
    Duration duration = const Duration(milliseconds: 300),
  }) async {
    if (!_running || (maxZoom != null && !maxZoom.isFinite)) return false;
    final target = renderedCamera?.cameraForBounds(
      bounds,
      padding: padding,
      center: center,
      minZoom: config.minZoom,
      maxZoom: (maxZoom ?? config.maxZoom).clamp(
        config.minZoom,
        config.maxZoom,
      ),
    );
    if (target == null) return false;
    return moveCamera(
      center: target.center,
      zoom: target.zoom,
      duration: duration,
    );
  }

  /// Moves to an absolute center and zoom using MapLibre Native's camera
  /// animation. The returned value is false if another camera move replaced it.
  Future<bool> moveCamera({
    required GeoLocation center,
    required double zoom,
    Duration duration = const Duration(milliseconds: 300),
  }) async {
    if (!_running) return false;
    final operation = ++_cameraOperation;
    await handleEvent(
      UserEvent.cameraMove(
        center: center,
        zoom: zoom,
        durationMillis: duration.inMilliseconds.clamp(0, 0xffffffff).toInt(),
      ),
    );
    if (duration > Duration.zero) await Future<void>.delayed(duration);
    return _running && operation == _cameraOperation;
  }

  /// Marks an in-flight [moveCamera] as cancelled. Native gestures also cancel
  /// the active camera transition on the render thread.
  void cancelCameraMove() {
    _cameraOperation++;
  }

  /// Resize the map
  Future<void> resize(MapSize newSize) {
    if (!_running) {
      return Future<void>.value();
    }

    _queuedOperations++;
    final next = _eventQueue.then((_) async {
      if (newSize == _requestedSize) {
        return;
      }

      try {
        await rlib.resizeSession(sessionId: sessionId, newSize: newSize);
        _requestedSize = newSize;
      } catch (e) {
        _log.severe('Error resizing map', e);
      }
    });
    _eventQueue = next.whenComplete(() => _queuedOperations--);
    return next;
  }

  /// Dispose of the controller and clean up resources
  Future<void> dispose() async {
    _running = false;

    try {
      await rlib.destroySession(sessionId: sessionId);
      await _renderedFrameSub?.cancel();
      await _renderedCamera.close();
      await _stateBroadcast.close();
    } catch (e) {
      _log.severe('Error disposing MapLibre map controller', e);
    }
    _textureId.dispose();
  }
}
