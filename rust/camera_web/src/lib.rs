//! Browser binding of `maplibre_camera`, the camera the native renderer uses.
//! Built with `wasm-bindgen --target no-modules`; see the README.

use maplibre_camera::{Camera, LatLng, Projection, Viewport};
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

/// The projection of a viewport laid out as [`WebCamera::viewport`] returns it.
fn projection(viewport: &[f64], width: f64, height: f64) -> Projection {
    Projection::from_viewport(
        &Viewport {
            x_min: viewport[0],
            x_max: viewport[1],
            y_min: viewport[2],
            y_max: viewport[3],
            bearing: viewport[4],
            pitch: viewport[5],
        },
        width,
        height,
    )
}

/// `GeoLocation.toScreen` for many places: `[latitude, longitude, ...]` in,
/// `[x, y, ...]` out.
#[wasm_bindgen]
pub fn places_to_screen(viewport: &[f64], width: f64, height: f64, places: &[f64]) -> Vec<f64> {
    let projection = projection(viewport, width, height);
    places
        .as_chunks::<2>()
        .0
        .iter()
        .flat_map(|place| {
            let (x, y) = projection.place_to_screen(LatLng {
                latitude: place[0],
                longitude: place[1],
            });
            [x, y]
        })
        .collect()
}

/// `ScreenLocation.toGeographical`: `[latitude, longitude]` under `(x, y)`.
#[wasm_bindgen]
pub fn screen_to_place(viewport: &[f64], width: f64, height: f64, x: f64, y: f64) -> Vec<f64> {
    let place = projection(viewport, width, height).screen_to_place(x, y);
    vec![place.latitude, place.longitude]
}

#[cfg(test)]
mod tests {
    use super::*;
    use maplibre_camera::{mercator_to_lat_lng, OFFSCREEN};

    /// The native renderer calls `Projection::place_to_screen` on a projection
    /// built from the same viewport; the browser binding must give the same.
    #[test]
    fn browser_and_native_agree_near_the_camera_plane() {
        let mut camera = WebCamera::new(10.0, 20.0, 4.0);
        camera.set_pitch(60.0);
        let (width, height) = (800.0, 600.0);
        let viewport = camera.viewport(width, height);
        let native = projection(&viewport, width, height);
        let distance = 1.5 * height;
        // Depths around the camera plane, as fractions of the camera distance.
        let places: Vec<f64> = [1.0, 0.02, 0.005, 0.00001, -0.005]
            .iter()
            .flat_map(|fraction| {
                let south = distance * (1.0 - fraction) / native.pitch.to_radians().sin();
                let place =
                    mercator_to_lat_lng(native.center_x, native.center_y - south / native.scale);
                [place.latitude, place.longitude]
            })
            .collect();

        let browser = places_to_screen(&viewport, width, height, &places);

        for (place, screen) in places
            .as_chunks::<2>()
            .0
            .iter()
            .zip(browser.as_chunks::<2>().0)
        {
            let expected = native.place_to_screen(LatLng {
                latitude: place[0],
                longitude: place[1],
            });
            assert_eq!((screen[0], screen[1]), expected);
        }
        assert!(
            browser[5] > 10_000.0,
            "just in front of the camera is visible"
        );
        assert_eq!(browser[9], OFFSCREEN);
    }
}
