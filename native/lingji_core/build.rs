use std::path::PathBuf;

fn main() {
    let root = PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../lame");
    let lib = root.join("libmp3lame");

    let mut build = cc::Build::new();
    build
        .include(&root)
        .include(root.join("include"))
        .include(&lib)
        .define("HAVE_CONFIG_H", "1")
        .flag_if_supported("-Wno-int-conversion")
        .flag_if_supported("-Wno-implicit-function-declaration");

    for entry in std::fs::read_dir(&lib).expect("read libmp3lame dir") {
        let path = entry.expect("dir entry").path();
        if path.extension().and_then(|e| e.to_str()) == Some("c") {
            build.file(path);
        }
    }
    build.compile("lingji_lame");

    let target = std::env::var("TARGET").unwrap_or_default();
    if target.contains("apple") {
        // Avoid clang stack-probe calls (___chkstk_darwin) unavailable on older iOS link targets.
        build.flag_if_supported("-fno-stack-check");
    }
    if target.contains("linux") || target.contains("darwin") || target.contains("android") {
        println!("cargo:rustc-link-lib=m");
    }
    println!("cargo:rerun-if-changed={}", root.display());
}
