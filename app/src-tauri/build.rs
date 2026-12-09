fn main() {
    // Declare the app's commands so capabilities can grant them explicitly
    // (the pages come from http://localhost:4000, a remote origin to Tauri).
    tauri_build::try_build(
        tauri_build::Attributes::new()
            .app_manifest(tauri_build::AppManifest::new().commands(&["collapse", "expand"])),
    )
    .expect("failed to run tauri-build");
}
