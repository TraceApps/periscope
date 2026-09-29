//! The web interface: the built Svelte app (web/dist), inside this program.
//! A path that isn't one of its files is one of its pages, and gets the app
//! itself, which shows the right page for it.

use axum::http::{StatusCode, Uri, header};
use axum::response::{IntoResponse, Response};
use rust_embed::RustEmbed;

#[derive(RustEmbed)]
#[folder = "web/dist"]
// A build without the web interface (no `npm run build` yet) still runs,
// and says so.
#[allow_missing = true]
struct Files;

pub async fn serve(uri: Uri) -> Response {
    let path = uri.path().trim_start_matches('/');
    if path.starts_with("api/") {
        return (StatusCode::NOT_FOUND, "Not found").into_response();
    }
    if let Some(file) = Files::get(path).filter(|_| !path.is_empty()) {
        // Built files carry a hash in their names: kept for good.
        let cache = if path.starts_with("assets/") {
            "public, max-age=31536000, immutable"
        } else {
            "no-cache"
        };
        return (
            [
                (header::CONTENT_TYPE, file.metadata.mimetype().to_owned()),
                (header::CACHE_CONTROL, cache.to_owned()),
            ],
            file.data,
        )
            .into_response();
    }
    match Files::get("index.html") {
        Some(page) => (
            [
                (header::CONTENT_TYPE, "text/html; charset=utf-8".to_owned()),
                (header::CACHE_CONTROL, "no-cache".to_owned()),
            ],
            page.data,
        )
            .into_response(),
        None => (
            StatusCode::SERVICE_UNAVAILABLE,
            "This build of Periscope Server has no web interface (build web/ first).",
        )
            .into_response(),
    }
}
