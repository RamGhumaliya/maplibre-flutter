/// Map sessions: MapLibre Native through the Rust bridge, MapLibre GL JS in
/// browsers. Both files expose the same functions.
library;

export 'rust/api/maplibre_api.dart'
    if (dart.library.js_interop) 'web/map_backend_web.dart';
