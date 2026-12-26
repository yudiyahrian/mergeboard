//! Connects people who work on the same board.
//!
//! The server is not special. It has a board of its own for every room and talks to everybody the
//! same way as two people would talk to each other. So it always knows what somebody missed while
//! they were offline, and it can be restarted at any time.

mod room;

use axum::Router;
use axum::extract::ws::WebSocketUpgrade;
use axum::extract::{Path, RawQuery, State};
use axum::http::StatusCode;
use axum::response::{IntoResponse, Redirect, Response};
use axum::routing::{any, get};
use room::Rooms;
use std::path::PathBuf;
use std::sync::Arc;
use tower_http::services::{ServeDir, ServeFile};

/// A message may not be longer than this. A board with a few thousand things fits.
const MOST_BYTES: usize = 4 << 20;

/// Where everything is.
#[derive(Clone, Debug)]
pub struct Settings {
    /// Boards are saved in this folder.
    pub data: PathBuf,
    /// The web version of the app, the result of `flutter build web`.
    pub app: PathBuf,
}

/// A running server.
#[derive(Clone, Debug)]
pub struct Server {
    rooms: Arc<Rooms>,
    app: PathBuf,
}

impl Server {
    pub fn new(settings: Settings) -> Self {
        Self { rooms: Arc::new(Rooms::new(settings.data)), app: settings.app }
    }

    pub fn router(&self) -> Router {
        Router::new()
            .route("/", get(start))
            .route("/rooms/{name}", any(enter))
            .fallback_service(ServeDir::new(&self.app))
            .with_state(self.clone())
    }

    /// Writes all open boards to the disk. Call this before the program ends.
    pub async fn save(&self) {
        self.rooms.save().await;
    }
}

/// Without a room in the address, everybody gets a new one. The address is the invitation.
async fn start(State(server): State<Server>, RawQuery(query): RawQuery, request: axum::extract::Request) -> Response {
    if query.is_none_or(|query| !query.contains("room=")) {
        return Redirect::temporary(&format!("/?room={}", new_name())).into_response();
    }
    match ServeFile::new(server.app.join("index.html")).try_call(request).await {
        Ok(page) => page.into_response(),
        Err(_) => (StatusCode::NOT_FOUND, "The app is missing. Build it with ./build.sh first.").into_response(),
    }
}

async fn enter(State(server): State<Server>, Path(name): Path<String>, upgrade: WebSocketUpgrade) -> Response {
    if !is_name(&name) {
        return StatusCode::NOT_FOUND.into_response();
    }
    upgrade
        .max_message_size(MOST_BYTES)
        .on_upgrade(move |socket| async move { server.rooms.visit(&name, socket).await })
}

/// The name becomes the name of a file, so there is not much it may contain.
fn is_name(name: &str) -> bool {
    (1..=40).contains(&name.len())
        && name.bytes().all(|byte| byte.is_ascii_lowercase() || byte.is_ascii_digit() || byte == b'-')
}

/// Twelve random letters, too many possibilities to guess.
fn new_name() -> String {
    let mut random = [0; 12];
    getrandom::fill(&mut random).expect("the system has random numbers");
    random.iter().map(|byte| char::from(b"abcdefghjkmnpqrstuvwxyz23456789-"[usize::from(byte % 31)])).collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_name_cannot_leave_the_folder() {
        for name in ["", "..", "a/b", "../secret", "A", "a b", "a.board", "ä", &"a".repeat(41)] {
            assert!(!is_name(name), "{name:?}");
        }
        assert!((0..100).all(|_| is_name(&new_name())));
        assert_ne!(new_name(), new_name());
    }
}
