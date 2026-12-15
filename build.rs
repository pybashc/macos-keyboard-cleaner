use std::{env, process::Command};

fn main() {
    println!("cargo:rerun-if-changed=src/menu.m");
    println!("cargo:rerun-if-changed=src/permission.h");
    let arch = match env::var("CARGO_CFG_TARGET_ARCH").unwrap().as_str() {
        "aarch64" => "arm64",
        "x86_64" => "x86_64",
        _ => panic!("Unsupported Mac architecture"),
    };
    let object = format!("{}/menu.o", env::var("OUT_DIR").unwrap());
    assert!(
        Command::new("xcrun")
            .args([
                "clang",
                "-arch",
                arch,
                "-mmacosx-version-min=13.0",
                "-fobjc-arc",
                "-Wall",
                "-Werror",
                "-Os",
                "-c",
                "src/menu.m",
                "-o",
                &object
            ])
            .status()
            .unwrap()
            .success()
    );
    println!("cargo:rustc-link-arg={object}");
    for framework in ["Cocoa", "ApplicationServices", "Carbon"] {
        println!("cargo:rustc-link-lib=framework={framework}");
    }
}
