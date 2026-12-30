use windows::core::{Result, HSTRING, PCWSTR};
use windows::Win32::Foundation::{HWND, RECT};
use windows::Win32::Graphics::Direct2D::Common::{D2D1_ALPHA_MODE_PREMULTIPLIED, D2D1_COLOR_F, D2D1_PIXEL_FORMAT, D2D_RECT_F};
use windows::Win32::Graphics::Direct2D::*;
use windows::Win32::Graphics::DirectWrite::*;
use windows::Win32::Graphics::Dxgi::Common::DXGI_FORMAT_B8G8R8A8_UNORM;
use windows::Win32::Graphics::Gdi::*;
use windows::Win32::Graphics::Imaging::{
    CLSID_WICImagingFactory, GUID_WICPixelFormat32bppPBGRA, IWICImagingFactory, WICBitmapDitherTypeNone, WICBitmapPaletteTypeCustom,
};
use windows::Win32::System::Com::{CoCreateInstance, CLSCTX_INPROC_SERVER};
use windows::Win32::UI::WindowsAndMessaging::HICON;

#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub struct Rect {
    pub x: f32,
    pub y: f32,
    pub w: f32,
    pub h: f32,
}

impl Rect {
    pub const fn new(x: f32, y: f32, w: f32, h: f32) -> Rect {
        Rect { x, y, w, h }
    }

    pub fn contains(self, x: f32, y: f32) -> bool {
        x >= self.x && y >= self.y && x < self.x + self.w && y < self.y + self.h
    }

    pub fn inset(self, x: f32, y: f32) -> Rect {
        Rect::new(self.x + x, self.y + y, self.w - 2.0 * x, self.h - 2.0 * y)
    }

    fn raw(self) -> D2D_RECT_F {
        D2D_RECT_F { left: self.x, top: self.y, right: self.x + self.w, bottom: self.y + self.h }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Color(pub u32, pub f32);

impl Color {
    fn raw(self) -> D2D1_COLOR_F {
        let part = |shift: u32| (self.0 >> shift & 0xFF) as f32 / 255.0;
        D2D1_COLOR_F { r: part(16), g: part(8), b: part(0), a: self.1 }
    }
}

#[derive(Clone, Copy, PartialEq)]
pub enum Align {
    Leading,
    Center,
    Trailing,
}

#[derive(Clone, Copy)]
pub struct Font {
    pub size: f32,
    pub bold: bool,
    pub symbol: bool,
}

pub struct Graphics {
    target: ID2D1DCRenderTarget,
    write: IDWriteFactory,
    imaging: IWICImagingFactory,
}

pub struct Bitmap {
    pub context: HDC,
    handle: HBITMAP,
    previous: HGDIOBJ,
    pub width: i32,
    pub height: i32,
    #[cfg_attr(not(test), allow(dead_code))]
    pub pixels: *const u32,
}

impl Drop for Bitmap {
    fn drop(&mut self) {
        unsafe {
            SelectObject(self.context, self.previous);
            let _ = DeleteObject(self.handle.into());
            let _ = DeleteDC(self.context);
        }
    }
}

impl Bitmap {
    fn new(width: i32, height: i32) -> Result<Bitmap> {
        let info = BITMAPINFO {
            bmiHeader: BITMAPINFOHEADER {
                biSize: size_of::<BITMAPINFOHEADER>() as u32,
                biWidth: width,
                biHeight: -height,
                biPlanes: 1,
                biBitCount: 32,
                biCompression: BI_RGB.0,
                ..Default::default()
            },
            ..Default::default()
        };
        let mut pixels = std::ptr::null_mut();
        unsafe {
            let context = CreateCompatibleDC(None);
            let handle = CreateDIBSection(Some(context), &info, DIB_RGB_COLORS, &mut pixels, None, 0)?;
            let previous = SelectObject(context, handle.into());
            Ok(Bitmap { context, handle, previous, width, height, pixels: pixels.cast() })
        }
    }

    pub fn present(&self, target: HDC) {
        unsafe {
            let _ = BitBlt(target, 0, 0, self.width, self.height, Some(self.context), 0, 0, SRCCOPY);
        }
    }
}

impl Graphics {
    pub fn new() -> Result<Graphics> {
        unsafe {
            let factory: ID2D1Factory = D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, None)?;
            let properties = D2D1_RENDER_TARGET_PROPERTIES {
                r#type: D2D1_RENDER_TARGET_TYPE_SOFTWARE,
                pixelFormat: D2D1_PIXEL_FORMAT { format: DXGI_FORMAT_B8G8R8A8_UNORM, alphaMode: D2D1_ALPHA_MODE_PREMULTIPLIED },
                ..Default::default()
            };
            let target = factory.CreateDCRenderTarget(&properties)?;
            target.SetTextAntialiasMode(D2D1_TEXT_ANTIALIAS_MODE_GRAYSCALE);
            Ok(Graphics {
                target,
                write: DWriteCreateFactory(DWRITE_FACTORY_TYPE_SHARED)?,
                imaging: CoCreateInstance(&CLSID_WICImagingFactory, None, CLSCTX_INPROC_SERVER)?,
            })
        }
    }

    pub fn render(&self, width: i32, height: i32, dpi: u32, draw: impl FnOnce(&Graphics)) -> Result<Bitmap> {
        let bitmap = Bitmap::new(width.max(1), height.max(1))?;
        unsafe {
            self.target.BindDC(bitmap.context, &RECT { left: 0, top: 0, right: bitmap.width, bottom: bitmap.height })?;
            self.target.SetDpi(dpi as f32, dpi as f32);
            self.target.BeginDraw();
            self.target.Clear(Some(&D2D1_COLOR_F::default()));
            draw(self);
            self.target.EndDraw(None, None)?;
            let _ = GdiFlush();
        }
        Ok(bitmap)
    }

    pub fn fill(&self, rect: Rect, radius: f32, color: Color) {
        unsafe {
            if let Ok(brush) = self.target.CreateSolidColorBrush(&color.raw(), None) {
                self.target.FillRoundedRectangle(&D2D1_ROUNDED_RECT { rect: rect.raw(), radiusX: radius, radiusY: radius }, &brush);
            }
        }
    }

    pub fn stroke(&self, rect: Rect, radius: f32, width: f32, color: Color) {
        unsafe {
            if let Ok(brush) = self.target.CreateSolidColorBrush(&color.raw(), None) {
                let shape = D2D1_ROUNDED_RECT { rect: rect.raw(), radiusX: radius, radiusY: radius };
                self.target.DrawRoundedRectangle(&shape, &brush, width, None);
            }
        }
    }

    pub fn rounded_gradient<const N: usize>(
        &self,
        rect: Rect,
        radius: f32,
        stroke: Option<f32>,
        start: (f32, f32),
        end: (f32, f32),
        stops: [(f32, Color); N],
    ) -> Result<()> {
        let stops = stops.map(|(position, color)| Common::D2D1_GRADIENT_STOP { position, color: color.raw() });
        let mut axis = D2D1_LINEAR_GRADIENT_BRUSH_PROPERTIES::default();
        (axis.startPoint.X, axis.startPoint.Y) = start;
        (axis.endPoint.X, axis.endPoint.Y) = end;
        let shape = D2D1_ROUNDED_RECT { rect: rect.raw(), radiusX: radius, radiusY: radius };
        unsafe {
            let stops = self.target.CreateGradientStopCollection(&stops, D2D1_GAMMA_2_2, D2D1_EXTEND_MODE_CLAMP)?;
            let brush = self.target.CreateLinearGradientBrush(&axis, None, &stops)?;
            match stroke {
                Some(width) => self.target.DrawRoundedRectangle(&shape, &brush, width, None),
                None => self.target.FillRoundedRectangle(&shape, &brush),
            }
        }
        Ok(())
    }

    pub fn path(&self, color: Color, stroke: Option<f32>, trace: impl FnOnce(&ID2D1GeometrySink)) -> Result<()> {
        unsafe {
            let factory = self.target.GetFactory()?;
            let geometry = factory.CreatePathGeometry()?;
            let sink = geometry.Open()?;
            trace(&sink);
            sink.Close()?;
            let brush = self.target.CreateSolidColorBrush(&color.raw(), None)?;
            if let Some(width) = stroke {
                let properties = D2D1_STROKE_STYLE_PROPERTIES {
                    startCap: D2D1_CAP_STYLE_ROUND,
                    endCap: D2D1_CAP_STYLE_ROUND,
                    lineJoin: D2D1_LINE_JOIN_ROUND,
                    miterLimit: 10.0,
                    ..Default::default()
                };
                let style = factory.CreateStrokeStyle(&properties, None)?;
                self.target.DrawGeometry(&geometry, &brush, width, &style);
            } else {
                self.target.FillGeometry(&geometry, &brush, None);
            }
        }
        Ok(())
    }

    pub fn text(&self, text: &str, rect: Rect, font: Font, align: Align, color: Color) {
        let wide: Vec<u16> = text.encode_utf16().collect();
        unsafe {
            let (Ok(format), Ok(brush)) = (self.format(font, align), self.target.CreateSolidColorBrush(&color.raw(), None)) else { return };
            self.target.DrawText(&wide, &format, &rect.raw(), &brush, D2D1_DRAW_TEXT_OPTIONS_CLIP, DWRITE_MEASURING_MODE_NATURAL);
        }
    }

    pub fn measure(&self, text: &str, font: Font) -> f32 {
        let wide: Vec<u16> = text.encode_utf16().collect();
        let mut metrics = DWRITE_TEXT_METRICS::default();
        unsafe {
            let Ok(format) = self.format(font, Align::Leading) else { return 0.0 };
            let Ok(layout) = self.write.CreateTextLayout(&wide, &format, 4000.0, 100.0) else { return 0.0 };
            let _ = layout.GetMetrics(&mut metrics);
        }
        metrics.width.ceil()
    }

    pub fn image(&self, icon: HICON) -> Option<ID2D1Bitmap> {
        unsafe {
            let source = self.imaging.CreateBitmapFromHICON(icon).ok()?;
            let converter = self.imaging.CreateFormatConverter().ok()?;
            converter
                .Initialize(&source, &GUID_WICPixelFormat32bppPBGRA, WICBitmapDitherTypeNone, None, 0.0, WICBitmapPaletteTypeCustom)
                .ok()?;
            self.target.CreateBitmapFromWicBitmap(&converter, None).ok()
        }
    }

    pub fn draw_image(&self, image: &ID2D1Bitmap, rect: Rect) {
        unsafe {
            self.target.DrawBitmap(image, Some(&rect.raw()), 1.0, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, None);
        }
    }

    fn format(&self, font: Font, align: Align) -> Result<IDWriteTextFormat> {
        let weight = if font.bold { DWRITE_FONT_WEIGHT_SEMI_BOLD } else { DWRITE_FONT_WEIGHT_NORMAL };
        let family = if font.symbol { windows::core::w!("Segoe MDL2 Assets") } else { windows::core::w!("Segoe UI") };
        let locale = HSTRING::from(crate::strings::current().code());
        unsafe {
            let format = self.write.CreateTextFormat(
                family,
                None,
                weight,
                DWRITE_FONT_STYLE_NORMAL,
                DWRITE_FONT_STRETCH_NORMAL,
                font.size,
                PCWSTR(locale.as_ptr()),
            )?;
            format.SetWordWrapping(DWRITE_WORD_WRAPPING_NO_WRAP)?;
            format.SetParagraphAlignment(DWRITE_PARAGRAPH_ALIGNMENT_CENTER)?;
            format.SetTextAlignment(match align {
                Align::Leading => DWRITE_TEXT_ALIGNMENT_LEADING,
                Align::Center => DWRITE_TEXT_ALIGNMENT_CENTER,
                Align::Trailing => DWRITE_TEXT_ALIGNMENT_TRAILING,
            })?;
            let sign = self.write.CreateEllipsisTrimmingSign(&format)?;
            format.SetTrimming(&DWRITE_TRIMMING { granularity: DWRITE_TRIMMING_GRANULARITY_CHARACTER, ..Default::default() }, &sign)?;
            Ok(format)
        }
    }
}

pub fn paint(window: HWND, bitmap: Result<Bitmap>) {
    let mut paint = PAINTSTRUCT::default();
    unsafe {
        let context = BeginPaint(window, &mut paint);
        if let Ok(bitmap) = bitmap {
            bitmap.present(context);
        }
        let _ = EndPaint(window, &paint);
    }
}
