//! Bindings to the bits of libva the GPU capture path uses: importing a
//! screen's GPU buffer as a surface, and the video processor that converts
//! and places it. FFmpeg's own bindings stop short of these.

fn main() {
    println!("cargo:rerun-if-changed=va_wrapper.h");
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() == Ok("windows") {
        windows_resources();
        return;
    }
    // libva is Linux's; Windows has its own path to the GPU (src/windows/).
    if std::env::var("CARGO_CFG_TARGET_OS").as_deref() != Ok("linux") {
        return;
    }
    println!("cargo:rustc-link-lib=va");
    let bindings = bindgen::Builder::default()
        .header("va_wrapper.h")
        .allowlist_function("va(CreateConfig|DestroyConfig|CreateContext|DestroyContext|CreateBuffer|DestroyBuffer|BeginPicture|RenderPicture|EndPicture|SyncSurface|CreateSurfaces|DestroySurfaces|ErrorStr|QueryVendorString)")
        .allowlist_type("VAProcPipelineParameterBuffer|VADRMPRIMESurfaceDescriptor|VASurfaceAttrib|VARectangle")
        .allowlist_var("VA_.*|VAProc.*|VAConfigAttrib.*|VASurfaceAttrib.*|VAProfileNone|VAEntrypointVideoProc|VAProcPipelineParameterBufferType")
        .derive_default(true)
        .generate()
        .expect("libva headers (install libva)");
    let out = std::path::PathBuf::from(std::env::var("OUT_DIR").unwrap());
    bindings.write_to_file(out.join("va.rs")).unwrap();
}


/// The program's name, version and icon, as Windows shows them: on its
/// notifications ("Periscope Agent", not "periscope-agent.exe"), in Task
/// Manager, Explorer and firewall prompts.
fn windows_resources() {
    println!("cargo:rerun-if-changed=icons/periscope-agent.ico");
    let version = std::env::var("CARGO_PKG_VERSION").unwrap();
    // Four numbers for Windows: 1.0.0-dev09 is 1.0.0.9 (a release, .0).
    let (plain, pre) = version.split_once('-').unwrap_or((&version, ""));
    let mut parts: Vec<u16> = plain.split('.').map(|p| p.parse().unwrap_or(0)).collect();
    parts.resize(3, 0);
    parts.push(pre.trim_start_matches(|c: char| !c.is_ascii_digit()).parse().unwrap_or(0));
    let numbers = parts.iter().map(u16::to_string).collect::<Vec<_>>().join(",");
    let icon = std::path::Path::new(&std::env::var("CARGO_MANIFEST_DIR").unwrap()).join("icons/periscope-agent.ico");
    let rc = format!(
        r#"1 ICON "{icon}"
1 VERSIONINFO
FILEVERSION {numbers}
PRODUCTVERSION {numbers}
FILEOS 0x40004
FILETYPE 0x1
BEGIN
  BLOCK "StringFileInfo"
  BEGIN
    BLOCK "040904b0"
    BEGIN
      VALUE "CompanyName", "Periscope"
      VALUE "FileDescription", "Periscope Agent"
      VALUE "ProductName", "Periscope Agent"
      VALUE "FileVersion", "{version}"
      VALUE "ProductVersion", "{version}"
      VALUE "InternalName", "periscope-agent"
      VALUE "OriginalFilename", "periscope-agent.exe"
      VALUE "LegalCopyright", "AGPL-3.0-only"
    END
  END
  BLOCK "VarFileInfo"
  BEGIN
    VALUE "Translation", 0x409, 1200
  END
END
"#,
        icon = icon.display().to_string().replace('\\', "/"),
    );
    let out = std::path::PathBuf::from(std::env::var("OUT_DIR").unwrap()).join("agent.rc");
    std::fs::write(&out, rc).unwrap();
    embed_resource::compile(&out, embed_resource::NONE).manifest_required().unwrap();
}
