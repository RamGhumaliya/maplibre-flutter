/// Shows a session's rendered map: its texture on native platforms, its
/// MapLibre GL JS element in browsers.
library;

export 'map_surface_native.dart'
    if (dart.library.js_interop) '../web/map_surface_web.dart';
