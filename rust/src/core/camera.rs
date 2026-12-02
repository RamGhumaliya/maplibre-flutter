//! Native adapter for the camera of `maplibre_camera`, which browsers also use
//! (compiled to WebAssembly), so both platforms move and project identically.
//!
//! The adapter only converts between the bridge types and the crate's own.

use std::ops::{Deref, DerefMut};

use crate::api::dart_types::{GeoLocation, MapViewport};

pub use maplibre_camera::{Projection, MAX_PITCH, MAX_ZOOM, MIN_ZOOM};

/// The bridge's viewport as a [`Projection`] for a screen of `width` x `height`.
pub fn projection_from_viewport(vp: &MapViewport, width: f64, height: f64) -> Projection {
    Projection::from_viewport(
        &maplibre_camera::Viewport {
            x_min: vp.x_min,
            x_max: vp.x_max,
            y_min: vp.y_min,
            y_max: vp.y_max,
            bearing: vp.bearing,
            pitch: vp.pitch,
        },
        width,
        height,
    )
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub struct Camera(maplibre_camera::Camera);

impl Camera {
    pub fn new(center: GeoLocation, zoom: f64) -> Self {
        Self(maplibre_camera::Camera::new(
            maplibre_camera::LatLng {
                latitude: center.latitude,
                longitude: center.longitude,
            },
            zoom,
        ))
    }

    pub fn center(&self) -> GeoLocation {
        let center = self.0.center();
        GeoLocation {
            latitude: center.latitude,
            longitude: center.longitude,
        }
    }

    pub fn viewport(&self, width: f64, height: f64) -> MapViewport {
        let vp = self.0.viewport(width, height);
        MapViewport {
            x_min: vp.x_min,
            x_max: vp.x_max,
            y_min: vp.y_min,
            y_max: vp.y_max,
            bearing: vp.bearing,
            pitch: vp.pitch,
        }
    }
}

impl Deref for Camera {
    type Target = maplibre_camera::Camera;

    fn deref(&self) -> &Self::Target {
        &self.0
    }
}

impl DerefMut for Camera {
    fn deref_mut(&mut self) -> &mut Self::Target {
        &mut self.0
    }
}
