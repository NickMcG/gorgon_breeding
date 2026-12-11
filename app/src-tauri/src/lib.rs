//! Overlay shell for the breeding planner (Phase 6c).
//!
//! One always-on-top window showing the local Phoenix server's pages, in one
//! of two modes:
//!
//! * expanded: docked to the right edge of the monitor's work area, 400 pt
//!   wide, full height, with a title bar; the normal pages.
//! * strip: 72 x 240 pt, no title bar, on the right edge, top a quarter of the way down;
//!   the `/strip` page (free slots, next timer, inbox count).
//!
//! Ctrl+Option+B switches between them (and shows a hidden window);
//! Ctrl+Option+Shift+B hides or shows the window. Pages call the `collapse`
//! and `expand` commands (see assets/js/app.js) for the same switch.
//!
//! A packaged build (Phase 6d) also starts and stops the bundled server; see
//! `server.rs`.

mod server;

use std::sync::Mutex;

use tauri::{
    LogicalSize, Manager, PhysicalPosition, PhysicalSize, Size, State, Url, WebviewWindow,
};
use tauri_plugin_global_shortcut::{Code, Modifiers, Shortcut, ShortcutState};

/// Expanded width, logical points (scaled per monitor).
const DOCK_WIDTH: f64 = 400.0;
const MIN_WIDTH: f64 = 320.0;
/// Strip size, logical points.
const STRIP_WIDTH: f64 = 72.0;
const STRIP_HEIGHT: f64 = 240.0;
/// The strip's top edge sits this fraction of the way down the screen.
const STRIP_TOP: f64 = 0.25;
/// Where the pages are served when the window shows something else (e.g. the
/// "waiting for the server" placeholder).
const DEFAULT_ORIGIN: &str = "http://localhost:4000";

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
enum Mode {
    Expanded,
    Strip,
}

struct Shell {
    mode: Mode,
    /// The page shown before collapsing, restored on expand.
    last_url: Option<Url>,
}

type ShellState = Mutex<Shell>;

/// Switches between expanded and strip (Ctrl+Option+B).
fn toggle_shortcut() -> Shortcut {
    Shortcut::new(Some(Modifiers::CONTROL | Modifiers::ALT), Code::KeyB)
}

/// Hides or shows the window (Ctrl+Option+Shift+B).
fn hide_shortcut() -> Shortcut {
    Shortcut::new(
        Some(Modifiers::CONTROL | Modifiers::ALT | Modifiers::SHIFT),
        Code::KeyB,
    )
}

/// The monitor's work area (excludes the menu bar and Dock) and scale.
fn work_area(
    window: &WebviewWindow,
) -> tauri::Result<Option<(PhysicalPosition<i32>, PhysicalSize<u32>, f64)>> {
    let monitor = match window.current_monitor()? {
        Some(m) => Some(m),
        None => window.primary_monitor()?,
    };
    Ok(monitor.map(|m| {
        let area = m.work_area();
        (area.position, area.size, m.scale_factor())
    }))
}

/// Docked to the right edge: full height, DOCK_WIDTH wide.
fn place_expanded(window: &WebviewWindow) -> tauri::Result<()> {
    window.set_decorations(true)?;
    window.set_resizable(true)?;
    window.set_min_size(Some(Size::Logical(LogicalSize::new(MIN_WIDTH, 200.0))))?;
    if let Some((pos, size, scale)) = work_area(window)? {
        let width = ((DOCK_WIDTH * scale).round() as u32).min(size.width);
        let x = pos.x + (size.width - width) as i32;
        window.set_size(PhysicalSize::new(width, size.height))?;
        window.set_position(PhysicalPosition::new(x, pos.y))?;
    }
    Ok(())
}

/// The strip: small, undecorated, on the right edge, top a quarter of the way down.
fn place_strip(window: &WebviewWindow) -> tauri::Result<()> {
    window.set_min_size(None::<Size>)?;
    window.set_decorations(false)?;
    window.set_resizable(false)?;
    if let Some((pos, size, scale)) = work_area(window)? {
        let width = ((STRIP_WIDTH * scale).round() as u32).min(size.width);
        let height = ((STRIP_HEIGHT * scale).round() as u32).min(size.height);
        let x = pos.x + (size.width - width) as i32;
        let y = pos.y + ((size.height as f64 * STRIP_TOP).round() as u32).min(size.height - height) as i32;
        window.set_size(PhysicalSize::new(width, height))?;
        window.set_position(PhysicalPosition::new(x, y))?;
    }
    Ok(())
}

/// The server's origin, from the page shown now if it is an http page.
fn origin(window: &WebviewWindow) -> String {
    match window.url() {
        Ok(url) if url.scheme() == "http" || url.scheme() == "https" => {
            url.origin().ascii_serialization()
        }
        _ => DEFAULT_ORIGIN.to_string(),
    }
}

fn page(window: &WebviewWindow, path: &str) -> Option<Url> {
    Url::parse(&format!("{}{}", origin(window), path)).ok()
}

fn collapse_window(window: &WebviewWindow, state: &ShellState) -> tauri::Result<()> {
    let mut shell = state.lock().unwrap();
    if shell.mode == Mode::Strip {
        return Ok(());
    }
    if let Ok(url) = window.url() {
        if url.path() != "/strip" {
            shell.last_url = Some(url);
        }
    }
    shell.mode = Mode::Strip;
    drop(shell);
    place_strip(window)?;
    if let Some(url) = page(window, "/strip") {
        window.navigate(url)?;
    }
    window.show()
}

/// Expands to the page shown before collapsing, or to `path` when given.
fn expand_window(
    window: &WebviewWindow,
    state: &ShellState,
    path: Option<&str>,
) -> tauri::Result<()> {
    let mut shell = state.lock().unwrap();
    let was_strip = shell.mode == Mode::Strip;
    shell.mode = Mode::Expanded;
    let back = shell.last_url.take();
    drop(shell);
    place_expanded(window)?;
    // Only a plain local page path ("/wild"), never a URL or "//host".
    let path = path.filter(|p| {
        p.starts_with('/') && !p.starts_with("//") && !p.contains(['@', '\\', ':'])
    });
    if let Some(url) = path.and_then(|p| page(window, p)) {
        window.navigate(url)?;
    } else if was_strip {
        if let Some(url) = back.or_else(|| page(window, "/")) {
            window.navigate(url)?;
        }
    }
    window.show()?;
    window.set_focus()
}

fn toggle(window: &WebviewWindow, state: &ShellState) -> tauri::Result<()> {
    let mode = state.lock().unwrap().mode;
    if !window.is_visible()? {
        // A hidden window comes back as it was.
        match mode {
            Mode::Expanded => expand_window(window, state, None),
            Mode::Strip => {
                place_strip(window)?;
                window.show()
            }
        }
    } else if mode == Mode::Expanded {
        collapse_window(window, state)
    } else {
        expand_window(window, state, None)
    }
}

fn hide_or_show(window: &WebviewWindow, state: &ShellState) -> tauri::Result<()> {
    if window.is_visible()? {
        window.hide()
    } else {
        let mode = state.lock().unwrap().mode;
        match mode {
            Mode::Expanded => expand_window(window, state, None),
            Mode::Strip => {
                place_strip(window)?;
                window.show()
            }
        }
    }
}

// `async`: run on the async runtime, not on the main thread inside the
// webview's IPC callback. A plain (sync) command runs there, and resizing the
// window, switching decorations and navigating the same webview from inside
// its own callback left the window gone after a click on the strip (Nick,
// 2026-12-11; the shortcut, which runs outside the callback, was fine).
#[tauri::command(async)]
fn collapse(window: WebviewWindow, state: State<'_, ShellState>) -> Result<(), String> {
    collapse_window(&window, &state).map_err(|e| e.to_string())
}

#[tauri::command(async)]
fn expand(
    window: WebviewWindow,
    state: State<'_, ShellState>,
    path: Option<String>,
) -> Result<(), String> {
    expand_window(&window, &state, path.as_deref()).map_err(|e| e.to_string())
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .manage::<ShellState>(Mutex::new(Shell {
            mode: Mode::Expanded,
            last_url: None,
        }))
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_shortcuts([toggle_shortcut(), hide_shortcut()])
                .expect("invalid shortcut")
                .with_handler(|app, shortcut, event| {
                    if event.state() != ShortcutState::Pressed {
                        return;
                    }
                    let Some(window) = app.get_webview_window("main") else {
                        return;
                    };
                    let state = app.state::<ShellState>();
                    let result = if *shortcut == toggle_shortcut() {
                        toggle(&window, &state)
                    } else if *shortcut == hide_shortcut() {
                        hide_or_show(&window, &state)
                    } else {
                        Ok(())
                    };
                    if let Err(e) = result {
                        log::error!("shortcut failed: {e}");
                    }
                })
                .build(),
        )
        .manage(server::Server::default())
        .invoke_handler(tauri::generate_handler![collapse, expand])
        .setup(|app| {
            app.handle().plugin(
                tauri_plugin_log::Builder::default()
                    .level(log::LevelFilter::Info)
                    .build(),
            )?;
            // The window starts hidden (tauri.conf.json) so it never flashes
            // at the default position; dock it, then show it.
            let window = app.get_webview_window("main").expect("main window missing");
            place_expanded(&window)?;
            window.show()?;
            // Packaged app: start the bundled server (debug builds use the
            // dev server from `mix phx.server`).
            if !cfg!(debug_assertions) {
                server::start(app.handle());
            }
            Ok(())
        })
        .build(tauri::generate_context!())
        .expect("error while building tauri application")
        .run(|app, event| {
            if let tauri::RunEvent::Exit = event {
                server::stop(app);
            }
        });
}
