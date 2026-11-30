fn main() {
    #[cfg(target_os = "macos")]
    macos::run();

    #[cfg(not(target_os = "macos"))]
    eprintln!("RustMD's native prototype requires macOS.");
}

#[cfg(target_os = "macos")]
mod macos;
