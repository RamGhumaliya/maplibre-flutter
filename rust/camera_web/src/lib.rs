//! Browser binding of `maplibre_camera`, the camera the native renderer uses.
//! Built with `wasm-bindgen --target no-modules`; see the README.

use maplibre_camera::{Camera, LatLng};
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub struct WebCamera(Camera);

#[wasm_bindgen]
impl WebCamera {
    #[wasm_bindgen(constructor)]
    pub fn new(latitude: f64, longitude: f64, zoom: f64) -> WebCamera {
        WebCamera(Camera::new(
            LatLng {
                latitude,
                longitude,
            },
            zoom,
        ))
    }

    #[wasm_bindgen(getter)]
    pub fn latitude(&self) -> f64 {
        self.0.center().latitude
    }

    #[wasm_bindgen(getter)]
    pub fn longitude(&self) -> f64 {
        self.0.center().longitude
    }

    #[wasm_bindgen(getter)]
    pub fn zoom(&self) -> f64 {
        self.0.zoom
    }

    #[wasm_bindgen(setter)]
    pub fn set_zoom(&mut self, zoom: f64) {
        self.0.zoom = zoom;
    }

    #[wasm_bindgen(getter)]
    pub fn bearing(&self) -> f64 {
        self.0.bearing
    }

    #[wasm_bindgen(setter)]
    pub fn set_bearing(&mut self, bearing: f64) {
        self.0.bearing = bearing;
    }

    #[wasm_bindgen(getter)]
    pub fn pitch(&self) -> f64 {
        self.0.pitch
    }

    #[wasm_bindgen(setter)]
    pub fn set_pitch(&mut self, pitch: f64) {
        self.0.pitch = pitch;
    }

    pub fn pan(&mut self, dx: f64, dy: f64, px: f64, py: f64, width: f64, height: f64) {
        self.0.pan(dx, dy, px, py, width, height);
    }

    pub fn zoom_to(&mut self, zoom: f64, px: f64, py: f64, width: f64, height: f64) {
        self.0.zoom_to(zoom, px, py, width, height);
    }

    pub fn rotate_by(&mut self, degrees: f64, px: f64, py: f64, width: f64, height: f64) {
        self.0.rotate_by(degrees, px, py, width, height);
    }

    pub fn pitch_by(&mut self, degrees: f64) {
        self.0.pitch_by(degrees);
    }

    /// `[x_min, x_max, y_min, y_max, bearing, pitch]`, as `Camera::viewport`.
    pub fn viewport(&self, width: f64, height: f64) -> Vec<f64> {
        let vp = self.0.viewport(width, height);
        vec![vp.x_min, vp.x_max, vp.y_min, vp.y_max, vp.bearing, vp.pitch]
    }

    /// Web Mercator position `[x, y]` of the ground under a screen position.
    pub fn unproject(&self, px: f64, py: f64, width: f64, height: f64) -> Vec<f64> {
        let (x, y) = self.0.projection(width, height).unproject(px, py);
        vec![x, y]
    }
}

/// Lowest, highest zoom and highest pitch the camera allows.
#[wasm_bindgen]
pub fn camera_limits() -> Vec<f64> {
    vec![
        maplibre_camera::MIN_ZOOM,
        maplibre_camera::MAX_ZOOM,
        maplibre_camera::MAX_PITCH,
    ]
}
