//! QR reading for device linking in the Flutter app. Only the phone scans (the desktop shows the code), so this
//! lives in the Flutter bridge, not in mihrab-core; Capacitor reads the same codes with jsQR (local-sync-ui.js). Input is one greyscale byte per pixel; output is the first readable
//! code's text. Like jsQR with `inversionAttempts: 'attemptBoth'`, a light-on-dark code is tried inverted too.

/// The first QR code found in a `width` x `height` greyscale image, or None.
pub fn decode_grey(width: usize, height: usize, pixels: &[u8]) -> Option<String> {
    if width == 0 || height == 0 || pixels.len() < width * height {
        return None;
    }
    let read = |invert: bool| {
        let mut img = rqrr::PreparedImage::prepare_from_greyscale(width, height, |x, y| {
            let v = pixels[y * width + x];
            if invert { 255 - v } else { v }
        });
        img.detect_grids().into_iter().find_map(|g| g.decode().ok().map(|(_, text)| text))
    };
    read(false).or_else(|| read(true))
}

#[cfg(test)]
mod tests {
    // A pairing-shaped payload drawn as pixels (4 px per module, quiet zone), read back, plain and inverted.
    fn draw(text: &str, invert: bool) -> (usize, Vec<u8>) {
        let code = qrcode::QrCode::new(text.as_bytes()).unwrap();
        let n = code.width();
        let (scale, quiet) = (4, 4);
        let side = (n + 2 * quiet) * scale;
        let mut px = vec![255u8; side * side];
        for y in 0..n {
            for x in 0..n {
                if code[(x, y)] == qrcode::Color::Dark {
                    for dy in 0..scale {
                        for dx in 0..scale {
                            px[((y + quiet) * scale + dy) * side + (x + quiet) * scale + dx] = 0;
                        }
                    }
                }
            }
        }
        if invert {
            px.iter_mut().for_each(|v| *v = 255 - *v);
        }
        (side, px)
    }

    #[test]
    fn reads_plain_and_inverted_codes() {
        let text = r#"{"v":1,"host":"192.168.1.20","port":47123,"code":"ABCD-1234"}"#;
        for invert in [false, true] {
            let (side, px) = draw(text, invert);
            assert_eq!(super::decode_grey(side, side, &px).as_deref(), Some(text));
        }
        assert_eq!(super::decode_grey(8, 8, &[255; 64]), None);
        assert_eq!(super::decode_grey(8, 8, &[0; 3]), None);
    }
}
