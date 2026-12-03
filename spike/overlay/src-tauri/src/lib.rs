use tauri::{Manager, PhysicalPosition, PhysicalSize, WebviewWindow};
use tauri_plugin_global_shortcut::{Code, Modifiers, Shortcut, ShortcutState};

/// Overlay width in logical points (scaled per monitor).
const DOCK_WIDTH: f64 = 400.0;

/// Ctrl+Option+B toggles the overlay.
fn toggle_shortcut() -> Shortcut {
    Shortcut::new(Some(Modifiers::CONTROL | Modifiers::ALT), Code::KeyB)
}

/// Snap the window to the right edge of its monitor's work area
/// (excludes the menu bar and Dock), full height, DOCK_WIDTH wide.
fn dock_right(window: &WebviewWindow) -> tauri::Result<()> {
    let monitor = match window.current_monitor()? {
        Some(m) => m,
        None => match window.primary_monitor()? {
            Some(m) => m,
            None => return Ok(()),
        },
    };
    let area = monitor.work_area();
    let width = ((DOCK_WIDTH * monitor.scale_factor()).round() as u32).min(area.size.width);
    let x = area.position.x + (area.size.width - width) as i32;
    window.set_size(PhysicalSize::new(width, area.size.height))?;
    window.set_position(PhysicalPosition::new(x, area.position.y))?;
    Ok(())
}

fn toggle(window: &WebviewWindow) -> tauri::Result<()> {
    if window.is_visible()? {
        window.hide()
    } else {
        dock_right(window)?;
        window.show()?;
        window.set_focus()
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_shortcuts([toggle_shortcut()])
                .expect("invalid shortcut")
                .with_handler(|app, shortcut, event| {
                    if event.state() == ShortcutState::Pressed && *shortcut == toggle_shortcut() {
                        if let Some(window) = app.get_webview_window("main") {
                            if let Err(e) = toggle(&window) {
                                log::error!("toggle failed: {e}");
                            }
                        }
                    }
                })
                .build(),
        )
        .setup(|app| {
            if cfg!(debug_assertions) {
                app.handle().plugin(
                    tauri_plugin_log::Builder::default()
                        .level(log::LevelFilter::Info)
                        .build(),
                )?;
            }
            // Window starts hidden (tauri.conf.json) so it never flashes at
            // the default position; dock it, then show it.
            let window = app
                .get_webview_window("main")
                .expect("main window missing");
            dock_right(&window)?;
            window.show()?;
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while building tauri application");
}
