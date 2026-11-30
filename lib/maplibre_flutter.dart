library;

export 'package:maplibre_flutter/src/map/widget.dart' show MapLibreMapWidget;

// MapLibre Native is only reachable through FFI; browsers get a no-op.
export 'package:maplibre_flutter/src/init_native.dart'
    if (dart.library.js_interop) 'package:maplibre_flutter/src/init_web.dart';

export 'package:maplibre_flutter/src/rust/api/dart_types.dart'
    show
        GeoLocation,
        ScreenLocation,
        MapViewport,
        MapSize,
        LayerConfig,
        MapInitConfig,
        Polygon,
        PolygonStyle,
        MapLibreColor,
        Point2,
        Point,
        UserEvent,
        PointStyle;
export 'package:maplibre_flutter/src/map/widget.dart';
export 'package:maplibre_flutter/src/extensions/color.dart';
export 'package:maplibre_flutter/src/map/controller.dart';
export 'package:maplibre_flutter/src/map/camera.dart';
export 'package:maplibre_flutter/src/layer/overlay/overlay.dart';
export 'package:maplibre_flutter/src/layer/feature/feature.dart';
export 'package:maplibre_flutter/src/overlay/widget/overlay_widget.dart';
export 'package:maplibre_flutter/src/overlay/polygon/polygon_draw_controller.dart';
export 'package:maplibre_flutter/src/overlay/polygon/polygon_edit_controller.dart';
export 'package:maplibre_flutter/src/overlay/polygon/overlay_polygon.dart';
export 'package:maplibre_flutter/src/layer/controller.dart';
export 'package:maplibre_flutter/src/layer/line_layer.dart';
export 'package:maplibre_flutter/src/layer/marker_layer.dart';
export 'package:maplibre_flutter/src/layer/marker_cluster_layer.dart'
    show MapLibreMarkerCluster, MapLibreMarkerClusterLayer;
export 'package:maplibre_flutter/src/layer/polygon_layer.dart';
export 'package:maplibre_flutter/src/projection/path_projection.dart'
    show MapLibrePathProjection;
export 'package:maplibre_flutter/src/projection/polygon_geometry.dart'
    show polygonCentroid;
export 'package:maplibre_flutter/src/widgets/polygon_overlay.dart';
export 'package:maplibre_flutter/src/widgets/cluster/cluster_controller.dart';
export 'package:maplibre_flutter/src/widgets/cluster/cluster_overlay.dart';
