fn main() {
    let target_os = std::env::var("CARGO_CFG_TARGET_OS").unwrap_or_default();
    let core_sha256 = std::env::var("CORE_SHA256").unwrap_or_default();
    let core_name = std::env::var("CORE_NAME").unwrap_or_else(|_| "FlClashCore.exe".to_string());
    let concord_sha256 = std::env::var("CONCORD_CORE_SHA256").unwrap_or_default();
    let concord_name = std::env::var("CONCORD_CORE_NAME").unwrap_or_else(|_| {
        if target_os == "windows" {
            "concord.exe"
        } else {
            "concord"
        }
        .to_string()
    });
    let concord_tsnet_sha256 = std::env::var("CONCORD_TSNET_SHA256").unwrap_or_default();
    let concord_tsnet_name = std::env::var("CONCORD_TSNET_NAME").unwrap_or_else(|_| {
        match target_os.as_str() {
            "windows" => "concord_tsnet.dll",
            "macos" => "libconcord_tsnet.dylib",
            _ => "libconcord_tsnet.so",
        }
        .to_string()
    });
    println!("cargo:rustc-env=CORE_SHA256={}", core_sha256);
    println!("cargo:rustc-env=CORE_NAME={}", core_name);
    println!("cargo:rustc-env=CONCORD_CORE_SHA256={}", concord_sha256);
    println!("cargo:rustc-env=CONCORD_CORE_NAME={}", concord_name);
    println!(
        "cargo:rustc-env=CONCORD_TSNET_SHA256={}",
        concord_tsnet_sha256
    );
    println!("cargo:rustc-env=CONCORD_TSNET_NAME={}", concord_tsnet_name);
    println!("cargo:rerun-if-env-changed=CORE_SHA256");
    println!("cargo:rerun-if-env-changed=CORE_NAME");
    println!("cargo:rerun-if-env-changed=CONCORD_CORE_SHA256");
    println!("cargo:rerun-if-env-changed=CONCORD_CORE_NAME");
    println!("cargo:rerun-if-env-changed=CONCORD_TSNET_SHA256");
    println!("cargo:rerun-if-env-changed=CONCORD_TSNET_NAME");
}
