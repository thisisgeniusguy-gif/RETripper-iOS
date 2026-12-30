// SPDX-License-Identifier: GPL-3.0-or-later
import Foundation

enum Sun {
    /// True when the sun is below the horizon. Uses NOAA's low-precision solar position.
    static func isNight(at p: GeoPoint, date: Date) -> Bool {
        let d = date.timeIntervalSince1970 / 86400 - 10957.5 // days since J2000
        let rad = Double.pi / 180
        let g = (357.529 + 0.98560028 * d) * rad
        let q = 280.459 + 0.98564736 * d
        let l = (q + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let e = 23.439 * rad
        let ra = atan2(cos(e) * sin(l), cos(l))
        let dec = asin(sin(e) * sin(l))
        let sidereal = (280.46062 + 360.98564737 * d + p.lon) * rad
        let altitude = asin(sin(p.lat * rad) * sin(dec) + cos(p.lat * rad) * cos(dec) * cos(sidereal - ra))
        return altitude < -0.833 * rad
    }
}

enum MapLink {
    static func isGoogle(_ url: URL) -> Bool {
        guard url.scheme == "https", let h = url.host?.lowercased() else { return false }
        return h == "maps.app.goo.gl" || h == "goo.gl"
            || h.range(of: "^(www\\.|maps\\.)?google\\.(com|co\\.in)$", options: .regularExpression) != nil
    }

    /// Finds coordinates in "19.2183, 72.9781" or in a full Google Maps link.
    static func coordinates(in text: String) -> GeoPoint? {
        let s = text.removingPercentEncoding ?? text
        let n = "(-?\\d{1,3}\\.\\d+)"
        // Pin first, then query, then map centre: the centre can be far from the pin.
        for pattern in ["!3d\(n)!4d\(n)", "[?&](?:q|query|destination|daddr|ll)=\(n),\\s*\(n)",
                        "@\(n),\(n)", "^\\s*\(n)\\s*,\\s*\(n)\\s*$"] {
            guard let re = try? NSRegularExpression(pattern: pattern),
                  let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
                  let a = Range(m.range(at: 1), in: s), let b = Range(m.range(at: 2), in: s),
                  let lat = Double(s[a]), let lon = Double(s[b]), abs(lat) <= 90, abs(lon) <= 180
            else { continue }
            return GeoPoint(lat: lat, lon: lon)
        }
        return nil
    }
}
