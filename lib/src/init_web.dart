import 'web/web_math.dart';

/// Whether maps can be rendered on this platform.
///
/// Browsers draw maps with MapLibre GL JS, which the application serves from
/// its `maplibre-gl/` folder.
const bool isMapLibreSupported = true;

/// The script loads with the first map, so a failure is reported by that map
/// instead of stopping the application.
Future<void> initMapLibre({String? cachePath}) async => registerWebMapMath();
