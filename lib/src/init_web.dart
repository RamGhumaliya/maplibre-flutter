/// Whether maps can be rendered on this platform.
///
/// There is no browser renderer yet: show a placeholder instead of creating a
/// map widget or controller.
const bool isMapLibreSupported = false;

/// Does nothing in the browser, so applications can call it unconditionally.
Future<void> initMapLibre({String? cachePath}) async {}
