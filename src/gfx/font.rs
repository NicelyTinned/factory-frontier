//! Built-in 8x8 bitmap font (public domain `font8x8`), baked into an atlas.
//!
//! Each glyph sits in a 10x10 cell with 1px of transparent padding so that
//! nearest-neighbour sampling at any scale never bleeds into neighbours.

use ab_glyph::{point, Font as AbFont, FontRef, PxScale, ScaleFont};

use crate::assets::TextureData;
use font8x8::legacy::BASIC_LEGACY;

const CELL: usize = 10;
const COLS: usize = 16;
const ROWS: usize = 8;
pub const ATLAS_W: u32 = (COLS * CELL) as u32;
pub const ATLAS_H: u32 = (ROWS * CELL) as u32;

pub struct Font {
    pub uv: [[f32; 4]; 128],
    pub blank: [bool; 128],
}

impl Font {
    pub fn new() -> Self {
        let mut uv = [[0.0; 4]; 128];
        let mut blank = [false; 128];
        for c in 0..128usize {
            let (col, row) = (c % COLS, c / COLS);
            let x0 = (col * CELL + 1) as f32 / ATLAS_W as f32;
            let y0 = (row * CELL + 1) as f32 / ATLAS_H as f32;
            let x1 = (col * CELL + 9) as f32 / ATLAS_W as f32;
            let y1 = (row * CELL + 9) as f32 / ATLAS_H as f32;
            uv[c] = [x0, y0, x1, y1];
            blank[c] = BASIC_LEGACY[c].iter().all(|&r| r == 0);
        }
        Self { uv, blank }
    }
}

impl Default for Font {
    fn default() -> Self {
        Self::new()
    }
}

/// White glyphs on transparent, RGBA8. Tinted by the draw colour.
pub fn atlas() -> TextureData {
    let (w, h) = (ATLAS_W as usize, ATLAS_H as usize);
    let mut pixels = vec![0u8; w * h * 4];
    for c in 0..128usize {
        let (col, row) = (c % COLS, c / COLS);
        for (gy, bits) in BASIC_LEGACY[c].iter().enumerate() {
            for gx in 0..8usize {
                // font8x8: bit 0 is the left-most pixel of the row.
                if bits & (1 << gx) != 0 {
                    let px = col * CELL + 1 + gx;
                    let py = row * CELL + 1 + gy;
                    let i = (py * w + px) * 4;
                    pixels[i..i + 4].copy_from_slice(&[255, 255, 255, 255]);
                }
            }
        }
    }
    TextureData { width: ATLAS_W, height: ATLAS_H, nearest: true, pixels }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Renders 'A' as ASCII to prove bit order / UV layout are right.
    #[test]
    fn glyph_a_looks_like_an_a() {
        let t = atlas();
        let f = Font::new();
        let uv = f.uv[b'A' as usize];
        let (x0, y0) = ((uv[0] * ATLAS_W as f32).round() as usize, (uv[1] * ATLAS_H as f32).round() as usize);
        let mut rows = Vec::new();
        for y in 0..8 {
            let mut s = String::new();
            for x in 0..8 {
                let i = ((y0 + y) * ATLAS_W as usize + x0 + x) * 4 + 3;
                s.push(if t.pixels[i] > 0 { '#' } else { '.' });
            }
            rows.push(s);
        }
        // 'A' is left/right symmetric. A wrong bit order would mirror it,
        // but would still be symmetric, so also pin the exact glyph rows
        // of an asymmetric letter below.
        // (font8x8 glyphs use the left 6 of 8 columns.)
        for r in &rows {
            let used = &r[..6];
            let rev: String = used.chars().rev().collect();
            assert_eq!(used, rev, "A should be symmetric:\n{}", rows.join("\n"));
        }
        println!("{}", rows.join("\n"));
        // 'L' has its vertical stroke on the LEFT and the foot along the bottom.
        let ruv = f.uv[b'L' as usize];
        let (lx, ly) = ((ruv[0] * ATLAS_W as f32).round() as usize, (ruv[1] * ATLAS_H as f32).round() as usize);
        let lit = |x: usize, y: usize| t.pixels[((ly + y) * ATLAS_W as usize + lx + x) * 4 + 3] > 0;
        assert!(lit(1, 0) || lit(0, 0) || lit(2, 0), "L stroke must be at the left, top row");
        assert!(!lit(7, 0), "L must be empty at the top-right (bit order check)");
        assert!((0..8).any(|x| lit(x, 6)), "L foot on the bottom rows");
        assert!(f.blank[b' ' as usize]);
        assert!(!f.blank[b'A' as usize]);
    }
}

// -------------------------------------------------------------------------
// User-loaded TrueType/OpenType fonts.
//
// Fonts are rasterized once at a 48px reference size into a padded atlas.
// Drawing then uses the same batched sprite path as images and the built-in
// bitmap font, so no font work is done on the render thread per frame.

pub const RASTER_SIZE: f32 = 48.0;
const FONT_CELL_W: usize = 64;
const FONT_CELL_H: usize = 64;
const FONT_COLS: usize = 16;
const FONT_ROWS: usize = 6;
const FONT_PAD: usize = 2;
const FONT_FIRST: usize = 32;
const FONT_LAST: usize = 126;
const FONT_GLYPHS: usize = FONT_LAST - FONT_FIRST + 1;
const FONT_ATLAS_W: usize = FONT_COLS * FONT_CELL_W;
const FONT_ATLAS_H: usize = FONT_ROWS * FONT_CELL_H;

#[derive(Clone, Copy, Debug, Default)]
pub struct RasterGlyph {
    /// UV rectangle of the glyph's visible pixels in the font atlas.
    pub uv: [f32; 4],
    pub width: f32,
    pub height: f32,
    /// Offset from the text cursor/baseline to the glyph's top-left.
    pub bearing_x: f32,
    pub bearing_y: f32,
    pub advance: f32,
    pub drawable: bool,
}

pub struct RasterFont {
    /// The regular texture id used by the renderer.
    pub texture: u32,
    /// Glyphs indexed by ASCII code point. Unknown characters use '?'.
    pub glyphs: Vec<RasterGlyph>,
    pub ascent: f32,
    pub line_height: f32,
    /// Pair kerning in reference pixels, indexed by (left - 32) * 95 + right - 32.
    pub kerning: Vec<f32>,
}

impl RasterFont {
    pub(crate) fn glyph(&self, ch: char) -> (usize, RasterGlyph) {
        let code = ch as usize;
        let code = if (FONT_FIRST..=FONT_LAST).contains(&code) { code } else { b'?' as usize };
        (code, self.glyphs[code])
    }

    fn kern(&self, left: usize, right: usize) -> f32 {
        if (FONT_FIRST..=FONT_LAST).contains(&left) && (FONT_FIRST..=FONT_LAST).contains(&right) {
            self.kerning[(left - FONT_FIRST) * FONT_GLYPHS + (right - FONT_FIRST)]
        } else {
            0.0
        }
    }

    pub fn measure(&self, text: &str, size: f32) -> (f32, f32) {
        if !(size.is_finite() && size > 0.0) {
            return (0.0, 0.0);
        }
        let scale = size / RASTER_SIZE;
        let mut x = 0.0f32;
        let mut widest = 0.0f32;
        let mut lines = 1usize;
        let mut previous: Option<usize> = None;
        for ch in text.chars() {
            if ch == '\n' {
                widest = widest.max(x);
                x = 0.0;
                lines += 1;
                previous = None;
                continue;
            }
            let (code, glyph) = self.glyph(ch);
            if ch == '\t' {
                x += self.glyphs[b' ' as usize].advance * scale * 4.0;
                previous = None;
                continue;
            }
            if let Some(prev) = previous {
                x += self.kern(prev, code) * scale;
            }
            x += glyph.advance * scale;
            previous = Some(code);
        }
        widest = widest.max(x);
        (widest, self.line_height * scale * lines as f32)
    }
}

/// Rasterize printable ASCII from a TrueType/OpenType font into a padded RGBA
/// atlas. The glyphs are white with coverage in alpha, so draw colours tint
/// them in the same way as the built-in font.
pub fn rasterize(bytes: &[u8]) -> Result<(TextureData, RasterFont), String> {
    if bytes.is_empty() {
        return Err("font file is empty".into());
    }
    let font = FontRef::try_from_slice(bytes).map_err(|e| format!("invalid TTF/OTF font: {e:?}"))?;
    let scale = PxScale::from(RASTER_SIZE);
    let scaled = font.as_scaled(scale);
    let ascent = scaled.ascent();
    let line_height = (ascent - scaled.descent() + scaled.line_gap()).max(1.0);

    let mut pixels = vec![0u8; FONT_ATLAS_W * FONT_ATLAS_H * 4];
    let mut glyphs = vec![RasterGlyph::default(); 128];
    let mut ids = vec![None; 128];

    for code in FONT_FIRST..=FONT_LAST {
        let ch = char::from_u32(code as u32).expect("printable ASCII is valid Unicode");
        let id = font.glyph_id(ch);
        ids[code] = Some(id);
        let advance = scaled.h_advance(id).max(0.0);
        let positioned = id.with_scale_and_position(scale, point(0.0, ascent));
        let Some(outline) = font.outline_glyph(positioned) else {
            glyphs[code] = RasterGlyph { advance, ..RasterGlyph::default() };
            continue;
        };

        let bounds = outline.px_bounds();
        let min_x = bounds.min.x.floor();
        let min_y = bounds.min.y.floor();
        let width = (bounds.max.x.ceil() - min_x).max(0.0) as usize;
        let height = (bounds.max.y.ceil() - min_y).max(0.0) as usize;
        let cell = code - FONT_FIRST;
        let cell_x = (cell % FONT_COLS) * FONT_CELL_W;
        let cell_y = (cell / FONT_COLS) * FONT_CELL_H;

        if width > FONT_CELL_W - FONT_PAD * 2 || height > FONT_CELL_H - FONT_PAD * 2 {
            return Err(format!("font glyph '{}' is too large for the atlas", ch));
        }
        if width > 0 && height > 0 {
            outline.draw(|x, y, coverage| {
                let px = cell_x + FONT_PAD + x as usize;
                let py = cell_y + FONT_PAD + y as usize;
                if px < cell_x + FONT_CELL_W && py < cell_y + FONT_CELL_H {
                    let i = (py * FONT_ATLAS_W + px) * 4;
                    pixels[i..i + 4].copy_from_slice(&[255, 255, 255, (coverage * 255.0).round() as u8]);
                }
            });
        }
        let x0 = (cell_x + FONT_PAD) as f32 / FONT_ATLAS_W as f32;
        let y0 = (cell_y + FONT_PAD) as f32 / FONT_ATLAS_H as f32;
        let x1 = (cell_x + FONT_PAD + width) as f32 / FONT_ATLAS_W as f32;
        let y1 = (cell_y + FONT_PAD + height) as f32 / FONT_ATLAS_H as f32;
        glyphs[code] = RasterGlyph {
            uv: [x0, y0, x1, y1],
            width: width as f32,
            height: height as f32,
            bearing_x: min_x,
            bearing_y: min_y - ascent,
            advance,
            drawable: width > 0 && height > 0,
        };
    }

    let mut kerning = vec![0.0; FONT_GLYPHS * FONT_GLYPHS];
    for left in FONT_FIRST..=FONT_LAST {
        for right in FONT_FIRST..=FONT_LAST {
            if let (Some(a), Some(b)) = (ids[left], ids[right]) {
                kerning[(left - FONT_FIRST) * FONT_GLYPHS + (right - FONT_FIRST)] = scaled.kern(a, b);
            }
        }
    }

    let data = TextureData {
        width: FONT_ATLAS_W as u32,
        height: FONT_ATLAS_H as u32,
        nearest: false,
        pixels,
    };
    let raster_font = RasterFont {
        texture: 0, // Assets assigns the real texture id after registration.
        glyphs,
        ascent,
        line_height,
        kerning,
    };
    Ok((data, raster_font))
}
