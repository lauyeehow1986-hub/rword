#![deny(unsafe_code)]

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};
use std::fs::File;
use std::io::BufReader;
use std::ops::{Add, AddAssign};
use std::path::{Path, PathBuf};
use std::process::Command;

/// Per-page perceptual visual comparison result using Wang et al. (2004) windowed `SSIM`/`DSSIM`.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct PageDiffMetric {
    pub page: usize,
    pub width_a: u32,
    pub height_a: u32,
    pub width_b: u32,
    pub height_b: u32,
    pub compared_width: u32,
    pub compared_height: u32,
    pub dimension_mismatch: bool,
    pub ssim: f64,
    pub dssim: f64,
}

/// Aggregated multi-page `PDF` visual comparison summary.
#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct VisualDiffSummary {
    pub dpi: u32,
    pub pages_a: usize,
    pub pages_b: usize,
    pub pages_compared: usize,
    pub page_count_mismatch: bool,
    pub mean_ssim: f64,
    pub min_ssim: f64,
    pub mean_dssim: f64,
    pub max_dssim: f64,
    pub pages: Vec<PageDiffMetric>,
}

/// Decoded BT.601 luminance buffer normalized to `[0.0, 255.0]`.
#[derive(Debug, Clone)]
pub struct LumaImage {
    pub width: u32,
    pub height: u32,
    pub pixels: Vec<f64>,
}

#[derive(Debug, Clone, Copy, Default)]
struct Moment5 {
    x: f64,
    y: f64,
    xx: f64,
    yy: f64,
    xy: f64,
}

impl Add for Moment5 {
    type Output = Self;

    fn add(self, rhs: Self) -> Self {
        Self {
            x: self.x + rhs.x,
            y: self.y + rhs.y,
            xx: self.xx + rhs.xx,
            yy: self.yy + rhs.yy,
            xy: self.xy + rhs.xy,
        }
    }
}

impl AddAssign for Moment5 {
    fn add_assign(&mut self, rhs: Self) {
        self.x += rhs.x;
        self.y += rhs.y;
        self.xx += rhs.xx;
        self.yy += rhs.yy;
        self.xy += rhs.xy;
    }
}

#[inline]
fn bt601_luma(r: u8, g: u8, b: u8) -> f64 {
    0.299 * f64::from(r) + 0.587 * f64::from(g) + 0.114 * f64::from(b)
}

/// Decode a `PNG` (`RGBA`, `RGB`, `Grayscale`, `GrayscaleAlpha`, or indexed via expansion)
/// into BT.601 luminance values in `[0.0, 255.0]`.
pub fn decode_png_to_luma(path: &Path) -> Result<LumaImage> {
    let file =
        File::open(path).with_context(|| format!("Failed to open PNG {}", path.display()))?;
    let mut decoder = png::Decoder::new(BufReader::new(file));
    decoder.set_transformations(png::Transformations::normalize_to_color8());

    let mut reader = decoder
        .read_info()
        .with_context(|| format!("Failed to read PNG header {}", path.display()))?;
    let buf_size = reader
        .output_buffer_size()
        .context("PNG output buffer size exceeded usize")?;
    let mut buf = vec![0u8; buf_size];
    let info = reader
        .next_frame(&mut buf)
        .with_context(|| format!("Failed to decode PNG frame {}", path.display()))?;
    if info.bit_depth != png::BitDepth::Eight {
        bail!(
            "Unsupported PNG bit depth {:?} after normalization in {}",
            info.bit_depth,
            path.display()
        );
    }

    let bytes = &buf[..info.buffer_size()];
    let pixel_count = (info.width as usize) * (info.height as usize);
    let mut pixels = Vec::with_capacity(pixel_count);

    match info.color_type {
        png::ColorType::Grayscale => {
            pixels.extend(bytes.iter().map(|&v| f64::from(v)));
        }
        png::ColorType::GrayscaleAlpha => {
            pixels.extend(bytes.as_chunks::<2>().0.iter().map(|px| f64::from(px[0])));
        }
        png::ColorType::Rgb => {
            pixels.extend(
                bytes
                    .as_chunks::<3>()
                    .0
                    .iter()
                    .map(|px| bt601_luma(px[0], px[1], px[2])),
            );
        }
        png::ColorType::Rgba => {
            pixels.extend(
                bytes
                    .as_chunks::<4>()
                    .0
                    .iter()
                    .map(|px| bt601_luma(px[0], px[1], px[2])),
            );
        }
        png::ColorType::Indexed => {
            bail!("Unexpected indexed PNG color type after EXPAND transform");
        }
    }

    Ok(LumaImage {
        width: info.width,
        height: info.height,
        pixels,
    })
}

/// Compute Wang et al. (2004) windowed luminance `SSIM` (`8x8` box window) and
/// `DSSIM = (1.0 - SSIM) / 2.0` between two `PNG` files.
///
/// When image dimensions differ, the overlapping top-left region is compared and
/// `dimension_mismatch` is set to `true`.
pub fn compute_png_ssim_dssim(path_a: &Path, path_b: &Path) -> Result<PageDiffMetric> {
    let img_a = decode_png_to_luma(path_a)?;
    let img_b = decode_png_to_luma(path_b)?;

    let cmp_w = img_a.width.min(img_b.width);
    let cmp_h = img_a.height.min(img_b.height);
    if cmp_w == 0 || cmp_h == 0 {
        bail!(
            "Cannot compare empty image ({}x{} vs {}x{})",
            img_a.width,
            img_a.height,
            img_b.width,
            img_b.height
        );
    }

    let dimension_mismatch = img_a.width != img_b.width || img_a.height != img_b.height;
    let (ssim, dssim) = compute_luma_ssim(&img_a, &img_b, cmp_w, cmp_h)?;

    Ok(PageDiffMetric {
        page: 1,
        width_a: img_a.width,
        height_a: img_a.height,
        width_b: img_b.width,
        height_b: img_b.height,
        compared_width: cmp_w,
        compared_height: cmp_h,
        dimension_mismatch,
        ssim,
        dssim,
    })
}

fn compute_luma_ssim(
    img_a: &LumaImage,
    img_b: &LumaImage,
    cmp_w: u32,
    cmp_h: u32,
) -> Result<(f64, f64)> {
    const L: f64 = 255.0;
    const C1: f64 = (0.01 * L) * (0.01 * L);
    const C2: f64 = (0.03 * L) * (0.03 * L);

    let w = cmp_w as usize;
    let h = cmp_h as usize;
    let stride_a = img_a.width as usize;
    let stride_b = img_b.width as usize;

    let win_w = w.min(8);
    let win_h = h.min(8);
    let win_cols = w - win_w + 1;
    let win_rows = h - win_h + 1;
    let n = f64::from(u32::try_from(win_w * win_h).context("Window size overflow")?);

    // Separable 1x8 horizontal pass followed by 8x1 vertical pass avoids subtraction drift.
    let mut horiz = vec![Moment5::default(); h * win_cols];
    for y in 0..h {
        let row_a = &img_a.pixels[y * stride_a..y * stride_a + w];
        let row_b = &img_b.pixels[y * stride_b..y * stride_b + w];
        let out_row = &mut horiz[y * win_cols..(y + 1) * win_cols];
        for wx in 0..win_cols {
            let mut acc = Moment5::default();
            for dx in 0..win_w {
                let x_val = row_a[wx + dx];
                let y_val = row_b[wx + dx];
                acc += Moment5 {
                    x: x_val,
                    y: y_val,
                    xx: x_val * x_val,
                    yy: y_val * y_val,
                    xy: x_val * y_val,
                };
            }
            out_row[wx] = acc;
        }
    }

    let mut ssim_sum = 0.0_f64;
    for wy in 0..win_rows {
        for wx in 0..win_cols {
            let mut m = Moment5::default();
            for dy in 0..win_h {
                m += horiz[(wy + dy) * win_cols + wx];
            }
            let mu_x = m.x / n;
            let mu_y = m.y / n;
            let var_x = (m.xx / n - mu_x * mu_x).max(0.0);
            let var_y = (m.yy / n - mu_y * mu_y).max(0.0);
            let cov_xy = m.xy / n - mu_x * mu_y;

            let num = (2.0 * mu_x * mu_y + C1) * (2.0 * cov_xy + C2);
            let den = (mu_x * mu_x + mu_y * mu_y + C1) * (var_x + var_y + C2);
            ssim_sum += num / den;
        }
    }

    #[allow(clippy::cast_precision_loss)]
    let total_windows = (win_rows * win_cols) as f64;
    let ssim = (ssim_sum / total_windows).clamp(-1.0, 1.0);
    let dssim = ((1.0 - ssim) / 2.0).max(0.0);
    Ok((ssim, dssim))
}

fn probe_command(bin: &str, version_flag: &str) -> Option<String> {
    let out = Command::new(bin).arg(version_flag).output().ok()?;
    if !out.status.success() {
        return None;
    }
    let stdout = String::from_utf8_lossy(&out.stdout).trim().to_string();
    if stdout.is_empty() {
        Some(String::from_utf8_lossy(&out.stderr).trim().to_string())
    } else {
        Some(stdout)
    }
}

/// Return the installed Ghostscript binary name (`gswin64c` on Windows, `gs` on Unix) if available.
#[must_use]
pub fn find_ghostscript_binary() -> Option<&'static str> {
    let candidates: &[&str] = if cfg!(windows) {
        &["gswin64c", "gs"]
    } else {
        &["gs", "gswin64c"]
    };
    candidates
        .iter()
        .copied()
        .find(|bin| probe_command(bin, "--version").is_some())
}

/// Check whether either `pdftoppm` or Ghostscript (`gswin64c` / `gs`) is installed on `PATH`.
#[must_use]
pub fn has_pdf_rasterizer() -> bool {
    probe_command("pdftoppm", "-v").is_some() || find_ghostscript_binary().is_some()
}

/// Rasterize every page of a `PDF` file into sorted `PNG` files inside `out_dir` at `dpi`.
///
/// Prefers `pdftoppm` (`-png -r <dpi>`) and falls back to Ghostscript (`gswin64c` / `gs`).
pub fn rasterize_pdf_to_pngs(pdf_path: &Path, out_dir: &Path, dpi: u32) -> Result<Vec<PathBuf>> {
    if !pdf_path.exists() {
        bail!("PDF file not found: {}", pdf_path.display());
    }
    if dpi == 0 {
        bail!("DPI must be greater than zero");
    }
    std::fs::create_dir_all(out_dir)
        .with_context(|| format!("Failed to create raster output dir {}", out_dir.display()))?;

    if probe_command("pdftoppm", "-v").is_some() {
        let prefix = out_dir.join("page");
        let out = Command::new("pdftoppm")
            .arg("-png")
            .arg("-r")
            .arg(dpi.to_string())
            .arg(pdf_path)
            .arg(&prefix)
            .output()
            .context("Failed to execute pdftoppm")?;
        if !out.status.success() {
            bail!(
                "pdftoppm failed on {}: {}",
                pdf_path.display(),
                String::from_utf8_lossy(&out.stderr).trim()
            );
        }
    } else if let Some(gs_bin) = find_ghostscript_binary() {
        let out_pattern = out_dir.join("page-%04d.png");
        let out = Command::new(gs_bin)
            .args(["-dSAFER", "-dBATCH", "-dNOPAUSE", "-sDEVICE=png16m"])
            .arg(format!("-r{dpi}"))
            .arg(format!("-sOutputFile={}", out_pattern.display()))
            .arg(pdf_path)
            .output()
            .with_context(|| format!("Failed to execute {gs_bin}"))?;
        if !out.status.success() {
            bail!(
                "{gs_bin} failed on {}: {}",
                pdf_path.display(),
                String::from_utf8_lossy(&out.stderr).trim()
            );
        }
    } else {
        bail!("No PDF rasterizer found on PATH (tried pdftoppm, gswin64c, gs)");
    }

    collect_sorted_pngs(out_dir)
}

fn collect_sorted_pngs(dir: &Path) -> Result<Vec<PathBuf>> {
    let mut pages = Vec::new();
    for entry in std::fs::read_dir(dir)? {
        let path = entry?.path();
        if path
            .extension()
            .is_some_and(|ext| ext.eq_ignore_ascii_case("png"))
        {
            pages.push(path);
        }
    }
    pages.sort_by_key(|p| {
        let num = p
            .file_stem()
            .and_then(|s| s.to_str())
            .and_then(|s| s.rsplit('-').next())
            .and_then(|n| n.parse::<u32>().ok())
            .unwrap_or(u32::MAX);
        (num, p.file_name().map(std::ffi::OsString::from))
    });
    if pages.is_empty() {
        bail!(
            "PDF rasterizer produced zero PNG pages in {}",
            dir.display()
        );
    }
    Ok(pages)
}

/// Rasterize both `PDF` files at `dpi` and compute per-page and aggregate `SSIM`/`DSSIM` metrics.
pub fn compare_pdf_files(pdf_a: &Path, pdf_b: &Path, dpi: u32) -> Result<VisualDiffSummary> {
    let tmp = tempfile::TempDir::new().context("Failed to create temp dir for PDF diff")?;
    let dir_a = tmp.path().join("a");
    let dir_b = tmp.path().join("b");

    let ref_pages = rasterize_pdf_to_pngs(pdf_a, &dir_a, dpi)?;
    let cand_pages = rasterize_pdf_to_pngs(pdf_b, &dir_b, dpi)?;

    let pages_a = ref_pages.len();
    let pages_b = cand_pages.len();
    let pages_compared = pages_a.min(pages_b);
    if pages_compared == 0 {
        bail!("Zero comparable pages rendered between PDFs");
    }

    let mut page_metrics = Vec::with_capacity(pages_compared);
    let mut total_ssim = 0.0_f64;
    let mut accumulated_dissimilarity = 0.0_f64;
    let mut min_ssim = f64::INFINITY;
    let mut max_dssim = 0.0_f64;

    for idx in 0..pages_compared {
        let mut metric = compute_png_ssim_dssim(&ref_pages[idx], &cand_pages[idx])?;
        metric.page = idx + 1;
        total_ssim += metric.ssim;
        accumulated_dissimilarity += metric.dssim;
        min_ssim = min_ssim.min(metric.ssim);
        max_dssim = max_dssim.max(metric.dssim);
        page_metrics.push(metric);
    }

    let count_f64 = f64::from(u32::try_from(pages_compared).context("Page count overflow")?);
    Ok(VisualDiffSummary {
        dpi,
        pages_a,
        pages_b,
        pages_compared,
        page_count_mismatch: pages_a != pages_b,
        mean_ssim: total_ssim / count_f64,
        min_ssim,
        mean_dssim: accumulated_dissimilarity / count_f64,
        max_dssim,
        pages: page_metrics,
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::BufWriter;

    fn write_rgba_png(path: &Path, width: u32, height: u32, rgba: &[u8]) {
        let file = File::create(path).expect("create png");
        let mut encoder = png::Encoder::new(BufWriter::new(file), width, height);
        encoder.set_color(png::ColorType::Rgba);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer = encoder.write_header().expect("header");
        writer.write_image_data(rgba).expect("write data");
    }

    fn write_grayscale_png(path: &Path, width: u32, height: u32, gray: &[u8]) {
        let file = File::create(path).expect("create gray png");
        let mut encoder = png::Encoder::new(BufWriter::new(file), width, height);
        encoder.set_color(png::ColorType::Grayscale);
        encoder.set_depth(png::BitDepth::Eight);
        let mut writer = encoder.write_header().expect("header");
        writer.write_image_data(gray).expect("write data");
    }

    fn gradient_rgba(width: u32, height: u32) -> Vec<u8> {
        let mut out = Vec::with_capacity((width * height * 4) as usize);
        for y in 0..height {
            for x in 0..width {
                let r = u8::try_from((x * 7 + y * 3) % 256).unwrap_or(0);
                let g = u8::try_from((x * 3 + y * 11) % 256).unwrap_or(0);
                let b = u8::try_from((x * 5 + y * 5) % 256).unwrap_or(0);
                out.extend_from_slice(&[r, g, b, 255]);
            }
        }
        out
    }

    fn build_minimal_pdf_bytes() -> Vec<u8> {
        let stream = b"0.20 0.40 0.80 rg\n20 20 160 160 re f\n";
        let objects = [
            "1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n".to_string(),
            "2 0 obj\n<< /Type /Pages /Kids [3 0 R] /Count 1 >>\nendobj\n".to_string(),
            "3 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 200 200] /Contents 4 0 R >>\nendobj\n"
                .to_string(),
            format!(
                "4 0 obj\n<< /Length {} >>\nstream\n{}endstream\nendobj\n",
                stream.len(),
                String::from_utf8_lossy(stream)
            ),
        ];

        let mut pdf = Vec::from(b"%PDF-1.4\n".as_slice());
        let mut offsets = Vec::with_capacity(objects.len());
        for obj in &objects {
            offsets.push(pdf.len());
            pdf.extend_from_slice(obj.as_bytes());
        }

        let xref_offset = pdf.len();
        pdf.extend_from_slice(format!("xref\n0 {}\n", objects.len() + 1).as_bytes());
        pdf.extend_from_slice(b"0000000000 65535 f \n");
        for off in offsets {
            pdf.extend_from_slice(format!("{off:010} 00000 n \n").as_bytes());
        }
        pdf.extend_from_slice(
            format!(
                "trailer\n<< /Size {} /Root 1 0 R >>\nstartxref\n{xref_offset}\n%%EOF\n",
                objects.len() + 1
            )
            .as_bytes(),
        );
        pdf
    }

    #[test]
    fn identical_pngs_yield_unit_ssim_and_zero_dssim() {
        let dir = tempfile::tempdir().expect("tempdir");
        let a = dir.path().join("a.png");
        let b = dir.path().join("b.png");
        let pixels = gradient_rgba(64, 64);
        write_rgba_png(&a, 64, 64, &pixels);
        write_rgba_png(&b, 64, 64, &pixels);

        let m = compute_png_ssim_dssim(&a, &b).expect("ssim");
        assert!(!m.dimension_mismatch);
        assert!(m.ssim > 0.999_999, "expected ssim ~ 1.0, got {}", m.ssim);
        assert!(m.dssim < 1e-6, "expected dssim ~ 0.0, got {}", m.dssim);
    }

    #[test]
    fn perturbed_png_yields_moderate_dssim() {
        let dir = tempfile::tempdir().expect("tempdir");
        let a = dir.path().join("a.png");
        let b = dir.path().join("b.png");
        let pixels_a = gradient_rgba(64, 64);
        let mut pixels_b = pixels_a.clone();
        for y in 16usize..32usize {
            for x in 16usize..32usize {
                let idx = (y * 64 + x) * 4;
                pixels_b[idx] = 255;
                pixels_b[idx + 1] = 255;
                pixels_b[idx + 2] = 255;
            }
        }
        write_rgba_png(&a, 64, 64, &pixels_a);
        write_rgba_png(&b, 64, 64, &pixels_b);

        let m = compute_png_ssim_dssim(&a, &b).expect("ssim");
        assert!(m.ssim < 1.0, "expected ssim < 1.0, got {}", m.ssim);
        assert!(
            m.dssim > 0.0 && m.dssim < 0.5,
            "expected 0 < dssim < 0.5, got {}",
            m.dssim
        );
    }

    #[test]
    fn inverted_png_yields_high_dssim() {
        let dir = tempfile::tempdir().expect("tempdir");
        let a = dir.path().join("a.png");
        let b = dir.path().join("b.png");
        let pixels_a = gradient_rgba(48, 48);
        let pixels_b: Vec<u8> = pixels_a
            .as_chunks::<4>()
            .0
            .iter()
            .flat_map(|px| [255 - px[0], 255 - px[1], 255 - px[2], 255])
            .collect();
        write_rgba_png(&a, 48, 48, &pixels_a);
        write_rgba_png(&b, 48, 48, &pixels_b);

        let m = compute_png_ssim_dssim(&a, &b).expect("ssim");
        assert!(m.dssim > 0.4, "expected high dssim, got {}", m.dssim);
    }

    #[test]
    fn handles_dimension_mismatch_and_grayscale() {
        let dir = tempfile::tempdir().expect("tempdir");
        let a = dir.path().join("a.png");
        let b = dir.path().join("b.png");
        let gray_a = vec![180u8; 32 * 32];
        let gray_b = vec![180u8; 40 * 24];
        write_grayscale_png(&a, 32, 32, &gray_a);
        write_grayscale_png(&b, 40, 24, &gray_b);

        let m = compute_png_ssim_dssim(&a, &b).expect("ssim");
        assert!(m.dimension_mismatch);
        assert_eq!(m.compared_width, 32);
        assert_eq!(m.compared_height, 24);
        assert!(m.ssim > 0.999_999);
    }

    #[test]
    fn rasterize_pdf_to_pngs_smoke_test_when_installed() {
        if !has_pdf_rasterizer() {
            return;
        }
        let dir = tempfile::tempdir().expect("tempdir");
        let pdf_path = dir.path().join("tiny.pdf");
        let out_dir = dir.path().join("pages");
        std::fs::write(&pdf_path, build_minimal_pdf_bytes()).expect("write pdf");

        let pngs = rasterize_pdf_to_pngs(&pdf_path, &out_dir, 72).expect("rasterize");
        assert_eq!(pngs.len(), 1);
        assert!(pngs[0].exists());

        let summary = compare_pdf_files(&pdf_path, &pdf_path, 72).expect("self compare");
        assert_eq!(summary.pages_compared, 1);
        assert!(!summary.page_count_mismatch);
        assert!(summary.mean_ssim > 0.999_999);
        assert!(summary.mean_dssim < 1e-6);
    }
}
