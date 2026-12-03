import 'dart:ffi' as ffi;
import 'dart:io';

import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart'
    show ExternalLibrary;
import 'package:path_provider/path_provider.dart';

import 'rust/api/maplibre_api.dart' as rlib;
import 'rust/frb_generated.dart' as rlib_gen;

/// Whether maps can be rendered on this platform.
const bool isMapLibreSupported = true;

/// Whether the plugin's Rust code is linked into the running process, as it is
/// under the Rust shell, instead of living in a separate `libmaplibre_flutter`.
///
/// Older runners announced this with `FLUTTER_RUST_SHELL=1`; newer ones do not,
/// so also look for flutter_rust_bridge's exported symbols in the process.
bool _isRustShell() {
  if (Platform.environment['FLUTTER_RUST_SHELL'] == '1') {
    return true;
  }
  try {
    return ffi.DynamicLibrary.process().providesSymbol(
      'maplibre_flutter_frb_get_rust_content_hash',
    );
  } catch (_) {
    return false;
  }
}

Future<void> initMapLibre({String? cachePath}) async {
  final isRustShell = _isRustShell();
  await rlib_gen.RustLib.init(
    externalLibrary: isRustShell
        ? ExternalLibrary.process(iKnowHowToUseIt: true)
        : null,
  );
  rlib.maplibreFlutterInit(ffiPtr: ffi.NativeApi.initializeApiDLData.address);

  String? tileCachePath = cachePath;
  if (tileCachePath == null) {
    try {
      final cacheDir = await getApplicationCacheDirectory();
      await cacheDir.create(recursive: true);
      tileCachePath = '${cacheDir.path}/maplibre_tiles.sqlite';
    } catch (e) {
      tileCachePath = null;
    }
  }

  await rlib.setTileCachePath(path: tileCachePath);
}
