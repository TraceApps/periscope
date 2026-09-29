// The web interface is built into the binary (src/web.rs): a new build of
// it (web/dist) means building the server again.
fn main() {
    println!("cargo:rerun-if-changed=web/dist");
}
