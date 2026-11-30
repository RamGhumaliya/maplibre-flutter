/// Whether maps can be rendered on this platform.
///
/// Browsers draw maps with MapLibre GL JS, which the application serves from
/// its `maplibre-gl/` folder.
const bool isMapLibreSupported = true;

/// There is nothing to prepare: the script loads with the first map, so a
/// failure is reported by that map instead of stopping the application.
Future<void> initMapLibre({String? cachePath}) async {}
