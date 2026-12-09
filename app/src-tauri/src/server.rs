//! The bundled breeding server (Phase 6d).
//!
//! A packaged app carries a prod release of the Phoenix app in
//! `Contents/Resources/server` (scripts/package.sh). On launch the shell
//! starts it (`bin/gorgon start`, local only, port 4000), waits until the port
//! answers, then loads the pages; on quit it stops it (SIGTERM, then SIGKILL
//! after a few seconds). Output goes to ~/Library/Logs/GorgonBreeding/server.log.
//!
//! When something already answers on port 4000 (e.g. `mix phx.server` in a
//! terminal), no server is started and the window uses that one. Debug builds
//! (`cargo tauri dev`) never start one: they use the dev server.

use std::fs::{self, OpenOptions};
use std::net::{SocketAddr, TcpStream};
use std::path::{Path, PathBuf};
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use std::thread;
use std::time::{Duration, Instant};

use tauri::{AppHandle, Manager, Url};

pub const PORT: u16 = 4000;
const START_TIMEOUT: Duration = Duration::from_secs(90);
const STOP_TIMEOUT: Duration = Duration::from_secs(5);

/// The server process this app started, if any.
#[derive(Default)]
pub struct Server(pub Mutex<Option<Child>>);

fn addr() -> SocketAddr {
    SocketAddr::from(([127, 0, 0, 1], PORT))
}

pub fn answering() -> bool {
    TcpStream::connect_timeout(&addr(), Duration::from_millis(300)).is_ok()
}

fn log_path() -> Option<PathBuf> {
    std::env::var_os("HOME")
        .map(|h| PathBuf::from(h).join("Library/Logs/GorgonBreeding/server.log"))
}

fn spawn(bin: &Path) -> std::io::Result<Child> {
    let mut cmd = Command::new(bin);
    cmd.arg("start")
        .env("PHX_SERVER", "true")
        .env("PORT", PORT.to_string())
        // No Erlang distribution: no epmd daemon left behind, no node name.
        .env("RELEASE_DISTRIBUTION", "none")
        .stdin(Stdio::null());

    match log_path() {
        Some(path) => {
            if let Some(dir) = path.parent() {
                fs::create_dir_all(dir)?;
            }
            let out = OpenOptions::new().create(true).append(true).open(&path)?;
            let err = out.try_clone()?;
            cmd.stdout(out).stderr(err);
        }
        None => {
            cmd.stdout(Stdio::null()).stderr(Stdio::null());
        }
    }
    cmd.spawn()
}

/// Starts the bundled server unless one already answers, then loads `/` in
/// the main window once the port answers.
pub fn start(app: &AppHandle) {
    if !answering() {
        let bin = app
            .path()
            .resource_dir()
            .map(|d| d.join("server/bin/gorgon"));
        match bin {
            Ok(bin) if bin.exists() => match spawn(&bin) {
                Ok(child) => {
                    log::info!("started server pid {}", child.id());
                    *app.state::<Server>().0.lock().unwrap() = Some(child);
                }
                Err(e) => log::error!("could not start {}: {e}", bin.display()),
            },
            Ok(bin) => log::error!("no bundled server at {}", bin.display()),
            Err(e) => log::error!("no resource dir: {e}"),
        }
    } else {
        log::info!("port {PORT} already answers; using that server");
    }

    let handle = app.clone();
    thread::spawn(move || {
        let started = Instant::now();
        while !answering() {
            if started.elapsed() > START_TIMEOUT {
                log::error!("server did not answer within {START_TIMEOUT:?}");
                return;
            }
            // The server exited early (e.g. a startup error): stop waiting.
            if let Some(child) = handle.state::<Server>().0.lock().unwrap().as_mut() {
                if let Ok(Some(status)) = child.try_wait() {
                    log::error!("server exited early: {status}");
                    return;
                }
            }
            thread::sleep(Duration::from_millis(300));
        }
        if let (Some(window), Ok(url)) = (
            handle.get_webview_window("main"),
            Url::parse(&format!("http://localhost:{PORT}/")),
        ) {
            if let Err(e) = window.navigate(url) {
                log::error!("could not load the pages: {e}");
            }
        }
    });
}

/// Stops the server this app started: SIGTERM (the BEAM shuts down cleanly),
/// then SIGKILL if it is still running after STOP_TIMEOUT.
pub fn stop(app: &AppHandle) {
    let Some(mut child) = app.state::<Server>().0.lock().unwrap().take() else {
        return;
    };
    let pid = child.id().to_string();
    let _ = Command::new("/bin/kill").args(["-TERM", &pid]).status();
    let started = Instant::now();
    while started.elapsed() < STOP_TIMEOUT {
        if let Ok(Some(_)) = child.try_wait() {
            return;
        }
        thread::sleep(Duration::from_millis(100));
    }
    let _ = child.kill();
    let _ = child.wait();
}
