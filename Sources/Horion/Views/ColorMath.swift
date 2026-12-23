import Foundation

/// OKLCH and contrast maths for the event colours. Results are rounded to 8-bit sRGB, as the screen shows them.
enum ColorMath {
    private static func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    private static func gamma(_ v0: Double) -> Double { let v = max(0, min(1, v0)); return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055 }

    /// The WCAG 2 contrast ratio.
    static func contrast(_ a: RGB, _ b: RGB) -> Double {
        func luminance(_ c: RGB) -> Double { 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b) }
        let x = luminance(a), y = luminance(b)
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// Lightness, chroma and hue (radians).
    static func oklch(_ c: RGB) -> (L: Double, C: Double, H: Double) {
        let r = lin(c.r), g = lin(c.g), b = lin(c.b)
        let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
        let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
        let q = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
        let A = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * q
        let B = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * q
        return (0.2104542553 * l + 0.793617785 * m - 0.0040720468 * q, (A * A + B * B).squareRoot(), atan2(B, A))
    }

    private static func linear(_ L: Double, _ C: Double, _ H: Double) -> [Double] {
        let A = C * cos(H), B = C * sin(H)
        let l = pow(L + 0.3963377774 * A + 0.2158037573 * B, 3), m = pow(L - 0.1055613458 * A - 0.0638541728 * B, 3), q = pow(L - 0.0894841775 * A - 1.291485548 * B, 3)
        return [4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * q, -1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * q, -0.0041960863 * l - 0.7034186147 * m + 1.707614701 * q]
    }

    /// The sRGB colour of an OKLCH value. Outside sRGB only the chroma goes down, so lightness (and contrast) holds.
    static func fromOklch(_ L: Double, _ C: Double, _ H: Double) -> RGB {
        var c = C, v = linear(L, c, H)
        while c > 0 && v.contains(where: { $0 < -1e-4 || $0 > 1 + 1e-4 }) { c -= 0.002; v = linear(L, c, H) }
        let o = v.map { (gamma($0) * 255).rounded() / 255 }
        return RGB(o[0], o[1], o[2])
    }
}
