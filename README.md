# MapLibre Flutter

Flutter widgets and controllers backed by MapLibre Native through
[flutter_rust_bridge (FRB)](https://cjycode.com/flutter_rust_bridge/), which
generates the Dart/Rust bindings. Rendering uses
[rlutter](https://github.com/nrbnlulu/flutter), a Flutter Rust shell that provides
the GPU device and texture integration.

```dart
import 'package:maplibre_flutter/maplibre_flutter.dart';

await initMapLibre();
```

The public map APIs include `MapLibreMapWidget`, `MapLibreMapController`,
`MapLibreLineLayer`, `MapLibreMapState`, and `MapLibreColor`. Camera moves animate
through MapLibre Native. Initial zoom supports fractional values and per-map
minimum/maximum zoom. Raster base URL changes replace the previous source;
projected line overlays support opacity, casing, and dash patterns. Wheel zoom
claims pointer signals so an enclosing scroll view does not scroll too.

## Rendered camera and bounds fitting

Read `controller.renderedCamera` or listen to `renderedCameraStream` for
viewport geometry paired with the size of the completed texture frame. The
snapshot provides `center`, `zoom`, `visibleBounds`, `project`, and `unproject`.
Size, projection coordinates, and `fitBounds` padding use physical pixels;
`zoomForViewportWidth` can also report zoom using a logical layout width.

```dart
await controller.fitBounds(
  const MapLibreBounds(south: 30, west: 33, north: 33, east: 36),
  padding: const EdgeInsets.all(48),
  maxZoom: 16,
);
```

Call after the first completed frame. The fit keeps the frame's bearing and
pitch, and can place an optional geographic target at the padded area's center.

`MapLibreMarkerClusterLayer<T>` groups projected widget markers while keeping
the caller's item identities. Supply a `clusterBuilder` for grouped items and
use `fitBounds` with the cluster center if a tap should expand the group.

For form-owned geometry, import `package:maplibre_flutter/map_editing.dart`.
`MapLibrePolygonDraftEditor.edit()` supplies vertex and midpoint handles to
`MapLibreDragMarkers`; canceling a drag restores the pre-drag draft. The caller
decides when to validate and save the draft.

## Projected paths

Use `MapLibrePathProjection` for custom geographic polygon and line overlays.
It applies the rendered viewport's bearing and pitch and clips edges against the
camera near plane before perspective division. Point-only projection methods
return offscreen placeholders for hidden vertices and must not be used to join
polygon or polyline paths.

```dart
final projection = MapLibrePathProjection(viewport: viewport, size: size);
final polygonPath = projection.projectPolygon(vertices); // List<GeoLocation>
canvas.drawPath(polygonPath, fillPaint);
canvas.drawPath(polygonPath, borderPaint);
final containsPointer = polygonPath.contains(pointerPosition);

final linePath = projection.projectPolyline(track);
canvas.drawPath(linePath, linePaint);
```

Polyline paths contain separate contours across hidden runs, preserving gaps
instead of connecting visible endpoints through hidden geometry. Fully hidden
polygons return an empty path. `projectPoint` returns null for hidden/invalid
vertices, which is useful for editing handles. Rectangular viewport clipping
still belongs to the caller (for example, `ClipRect` or `Canvas.clipRect`).
Projection runs in Dart without initializing the native bridge. The built-in
line and polygon editing painters use this API; no Rust binding regeneration is
needed for this addition.

## Independent bridge

The Rust and Dart runtimes use a commit from upstream Flutter Rust Bridge's `master`:
[fzyzcjy/flutter_rust_bridge, revision d6449ef](https://github.com/fzyzcjy/flutter_rust_bridge/tree/d6449ef22715c8326b2c382b0c7dd6207b9d1e95),
version `2.14.0-beta.2`. Keep strict codegen-version and content-hash checks enabled.
The `native_symbol_prefix` configuration sets
`maplibre_flutter_` on this package's hash, dispatchers, and callback delivery.
Another FRB plugin can own its bridge in the same rlutter executable when it
uses a different prefix and a compatible shared Rust/Dart runtime. Register each
plugin once and initialize each generated Dart bridge separately.

Use the same Git FRB Dart dependency (or a matching root dependency override)
and Rust runtime revision for every bridge linked into the executable. This
package's Dart API does not depend on an application-owned hub. FRB is resolved
from the pinned remote Git dependency; the vendored Dart runtime and handwritten
namespace script have been removed.

`go-task codegen` installs the generator from the same upstream commit.
Regenerate Rust and Dart together after native API changes.

## Architecture

Dart widgets live in `lib/`, Rust bridge functions and types in `rust/src/api/`, and rendering and session management in `rust/src/core/`. MapLibre Native renders on a dedicated thread into textures owned by the Flutter Rust shell.

## Standalone builds

This fork uses the rlutter Rust shell and its GPU/texture SDK. Native builds
run through rlutter and Cargo. Standard Flutter platform Rust build hooks and
Cargokit are not provided; this does not add support for other Flutter shells.
Native tooling requires a C++ compiler, libclang for bindgen, and the platform
GPU dependencies required by the Rust shell. Run codegen in that same native
build environment.

Use `rlutter dart pub get`, then run it in `example` to prepare that runner's
SDK. Run `go-task run` to launch the Linux example. The `maplibre_native`
Cargo build script downloads and verifies the pinned core for Linux x86_64 or
Android ARM64. Set `MLN_CORE_CACHE_DIR` to an absolute path to share the cache
across builds. Android still requires the NDK and target-built libcurl.

Run `go-task codegen` after changing the public bridge API. It uses FRB 2.14.0-beta.2,
regenerates the standalone bindings and Freezed models, and preserves dependency
metadata. Run `rlutter dart analyze lib example/lib` to check Dart consumers.
The codegen Flutter SDK probe defaults to rlutter's cached Flutter SDK; set
`RLUTTER_FLUTTER_ROOT` to override its location.

## Using the Rust implementation in an application-owned bridge

The default Cargo feature `standalone-frb` enables this package's own generated
FRB dispatcher and stream entrypoint. This is a feature defined by this crate,
not a built-in FRB mode. In this README, "standalone" means that MapLibre owns
its Dart/Rust bridge and can be used independently of an application-owned hub.
Dart callers initialize that bridge with `initMapLibre()` and use the supplied
map widgets and controllers. Standalone use still requires rlutter's shell SDK
and GPU/texture integration; it does not mean support for every Flutter shell.

An application that owns its own FRB bridge can consume the implementation:

```toml
[dependencies]
maplibre_flutter = { git = "https://github.com/nrbnlulu/maplibre-flutter.git", rev = "<commit>", default-features = false }
```

The application must provide the matching flutter-plugin-sdk/wgpu patches and
register MapLibre capabilities once through `register_application`. It owns
its bridge initialization, DTO conversion and Dart adapters. Disabling the
feature excludes MapLibre's generated FRB dispatcher and sink-based frame
stream entrypoint. `rendered_map_frames(session_id)` instead returns a Tokio
watch receiver that the application can adapt to its own generated sink.

For synchronized Flutter overlays in a consuming application, create the session with
`create_synchronized_map_session` and apply each frame's `texture_id` and
`viewport` in the same Flutter update. The standard Dart controller handles
this automatically; custom texture widgets using it should listen to
`textureIdListenable`, since the active texture ID changes as frames arrive.

Other map APIs and Rust models remain available. FRB remains a Rust dependency
for the API annotations and supporting types; disabling `standalone-frb` does
not remove FRB from the dependency graph. The consuming application generates
and initializes its own bridge and routes its Dart adapters through that bridge.
This prevents the MapLibre standalone dispatcher from being linked alongside
the hub's dispatcher in the same native runner. MapLibre still needs rlutter's
GPU/texture SDK, and the hub must register its capabilities once. No T5hob
dependencies are required by this repository.

Cargo features are additive: every dependency on this crate in the application
must leave `standalone-frb` disabled. Another dependency enabling the default
feature will restore the standalone dispatch exports. Use `cargo tree -e
features` when diagnosing unexpected exports. The public Dart package uses its
standalone bridge; using an application-owned bridge requires application-side
Dart adapters, not just disabling a Cargo feature.

## Adding functions and types

- Internal Rust helpers need no Dart bindings. Add behavior and implementation
  types in the appropriate Rust modules.
- For standalone Dart APIs, expose functions and DTOs through `crate::api`,
  keep the existing public module paths, and run `go-task codegen`. Update
  explicit exports in `lib/maplibre_flutter.dart` for new public types.
- Functions whose signatures use generated FRB sinks must be gated behind
  `standalone-frb`. Provide a bridge-neutral receiver or callback helper for
  application-owned bridges, mark it `#[frb(ignore)]`, and delegate the
  standalone stream function to it.
- Application-owned bridges must update their own DTOs, conversions, wrapper
  functions and Dart exports when they adopt new implementation APIs. Their
  bindings are generated in the consuming application, not in this package.
- Keep generated dispatch edits out of handwritten code. The standalone bridge
  uses the generator's `native_symbol_prefix`; codegen produces the matching
  native exports and Dart lookups without a post-generation namespace patch.
  Application-owned bridges exclude the standalone dispatcher with
  `default-features = false`.

## Web

Browsers draw maps with [MapLibre GL JS](https://github.com/maplibre/maplibre-gl-js)
5.x, using the same widgets, controller and overlays as native platforms. Serve
these files of its `dist` folder, with its licence, from a `maplibre-gl/` folder
next to the application's `index.html`:

- `maplibre-gl.js`
- `maplibre-gl.css`

They are loaded with the first map, unless the page already includes them.

Also serve the map camera from the same folder. It is the Rust camera the native
renderer uses (`rust/camera`), built to WebAssembly so that browsers move and
project the map exactly like native platforms. With
[Task](https://taskfile.dev/), `rustup target add wasm32-unknown-unknown` and
`cargo install wasm-bindgen-cli --locked --version 0.2.118`, run:

```bash
task web.camera OUTPUT=/path/to/your_app/web/maplibre-gl
```

This writes `maplibre_camera_web.js` and `maplibre_camera_web_bg.wasm`. Serve the
`.wasm` file as `application/wasm` and the `.js` file as a JavaScript module.

For Hebrew and Arabic labels, also serve `dist/mapbox-gl-rtl-text.js` of
[`@mapbox/mapbox-gl-rtl-text`](https://github.com/mapbox/mapbox-gl-rtl-text) 0.3.0,
with its licence, from the same folder. Without it MapLibre GL JS draws such text
backwards.

Differences on web:

- `cachePath` is ignored: the browser caches tiles.
- Tile servers and style sources need CORS headers if they are on another origin.
