//! Tight with JPEG, against a real libvncserver. Run by hand:
//!
//! cargo test -p periscope-vnc --test tight_jpeg -- --ignored
//!
//! with a libvncserver on 127.0.0.1:5905, password "test123", showing
//! something photo-like (a gradient), which is what makes Tight use JPEG.

use std::time::{Duration, Instant};

use periscope_core::Quality;
use tokio::net::TcpStream;
use vnc::{PixelFormat, VncConnector, VncEncoding, VncEvent, X11Event};

#[tokio::test]
#[ignore = "needs a libvncserver on 127.0.0.1:5905"]
async fn jpeg_rectangles_arrive_and_decode() {
    let tcp = TcpStream::connect("127.0.0.1:5905").await.unwrap();
    let mut connector = VncConnector::new(tcp)
        .set_auth_method(async { Ok("test123".to_owned()) })
        .add_encoding(VncEncoding::Tight)
        .add_encoding(VncEncoding::Raw);
    for level in periscope_vnc::tight_levels(Quality::Auto) {
        connector = connector.add_encoding(level);
    }
    let client = connector
        .allow_shared(true)
        .set_pixel_format(PixelFormat::rgba())
        .build()
        .unwrap()
        .try_start()
        .await
        .unwrap()
        .finish()
        .unwrap();
    client.input(X11Event::Refresh).await.unwrap();

    let (mut jpeg, mut decoded, mut other) = (0, 0, 0);
    let deadline = Instant::now() + Duration::from_secs(5);
    while Instant::now() < deadline && decoded < 3 {
        match client.poll_event().await.unwrap() {
            Some(VncEvent::JpegImage(rect, data)) => {
                jpeg += 1;
                if let Some(rgba) = periscope_vnc::decode_jpeg(&data, rect.width, rect.height) {
                    decoded += 1;
                    // The test server's red follows x and blue is 128, so a
                    // pixel away from the moving square says whether the
                    // channels came out in RGBA order.
                    let (cx, cy) = (rect.width / 2, rect.height / 2);
                    let (x, y) = (rect.x + cx, rect.y + cy);
                    if !(250..450).contains(&y) {
                        let i = (usize::from(cy) * usize::from(rect.width) + usize::from(cx)) * 4;
                        let red = i32::from(rgba[i]);
                        let want = i32::from(x) * 255 / 1024;
                        assert!((red - want).abs() < 16, "red {red}, expected about {want}");
                        assert!(
                            (i32::from(rgba[i + 2]) - 128).abs() < 16,
                            "blue {}",
                            rgba[i + 2]
                        );
                        assert_eq!(rgba[i + 3], 255);
                    }
                }
            }
            Some(VncEvent::RawImage(..)) => other += 1,
            Some(_) => {}
            None => {
                tokio::time::sleep(Duration::from_millis(20)).await;
                client.input(X11Event::Refresh).await.unwrap();
            }
        }
    }
    println!("jpeg {jpeg}, decoded {decoded}, other {other}");
    assert!(jpeg > 0, "the server never used JPEG");
    assert_eq!(jpeg, decoded, "some JPEG rectangles didn't decode");
}
