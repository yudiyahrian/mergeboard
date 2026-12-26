//! Starts the server. It reads three settings from the environment: `PORT`, `DATA` and `APP`.

use mergeboard_server::{Server, Settings};
use std::env;
use tokio::net::TcpListener;

#[tokio::main]
async fn main() -> std::io::Result<()> {
    let setting = |name: &str, default: &str| env::var(name).unwrap_or_else(|_| default.to_owned());
    let settings = Settings { data: setting("DATA", "data").into(), app: setting("APP", "app/build/web").into() };
    let listener = TcpListener::bind(format!("0.0.0.0:{}", setting("PORT", "8787"))).await?;
    println!("Mergeboard is ready: http://localhost:{}", listener.local_addr()?.port());

    let server = Server::new(settings);
    let the_end = async {
        let _ = tokio::signal::ctrl_c().await;
    };
    axum::serve(listener, server.router()).with_graceful_shutdown(the_end).await?;
    server.save().await;
    Ok(())
}
