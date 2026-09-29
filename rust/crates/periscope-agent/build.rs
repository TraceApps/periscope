//! Bindings to the bits of libva the GPU capture path uses: importing a
//! screen's GPU buffer as a surface, and the video processor that converts
//! and places it. FFmpeg's own bindings stop short of these.

fn main() {
    println!("cargo:rerun-if-changed=va_wrapper.h");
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
