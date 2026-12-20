use std::process::Command;

fn main() {
    // Linker arguments for the firmware.
    // link.x comes from cortex-m-rt: vector table, reset handler, sections.
    // It includes memory.x, which embassy-stm32 writes for the chip.
    println!("cargo:rustc-link-arg-bins=-Tlink.x");
    // defmt.x keeps the defmt log strings in the .elf (not in flash).
    println!("cargo:rustc-link-arg-bins=-Tdefmt.x");
    // Don't page-align sections: the flash is small.
    println!("cargo:rustc-link-arg-bins=--nmagic");

    // The compiler version, for the start-up log line. Cargo passes the
    // compiler it uses in RUSTC; `rustc -V` prints e.g.
    // "rustc 1.100.1 (20ddd0171 2026-11-25)". main.rs reads it with env!().
    let rustc = std::env::var("RUSTC").unwrap_or_else(|_| "rustc".into());
    let version = Command::new(rustc)
        .arg("-V")
        .output()
        .ok()
        .and_then(|o| String::from_utf8(o.stdout).ok())
        .map(|s| s.trim().to_string())
        .unwrap_or_else(|| "rustc (unknown version)".into());
    println!("cargo:rustc-env=RUSTC_VERSION={version}");
    // build.rs runs again when the toolchain changes (RUSTC is part of
    // Cargo's fingerprint) or when this file changes.
    println!("cargo:rerun-if-changed=build.rs");
}
