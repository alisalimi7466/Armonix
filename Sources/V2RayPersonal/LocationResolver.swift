import Foundation

enum Country {
    static let codes = Set(Locale.Region.isoRegions.map(\.identifier).filter { $0.count == 2 })
    static func flag(_ code: String?) -> String {
        guard let code, codes.contains(code.uppercased()) else { return "🌐" }
        return String(String.UnicodeScalarView(code.uppercased().unicodeScalars.compactMap { UnicodeScalar(127397 + $0.value) }))
    }
    static func name(_ code: String?) -> String {
        guard let code else { return L("بدون پرچم", "No flag") }
        return Locale(identifier: UserDefaults.standard.string(forKey: "language") ?? "fa").localizedString(forRegionCode: code) ?? code
    }
    /// Read only an existing flag. Never infer country from an IP or hostname.
    static func hint(_ name: String) -> String? {
        let scalars = Array(name.unicodeScalars)
        guard scalars.count >= 2 else { return nil }
        for index in 0..<(scalars.count - 1) {
            let first = scalars[index].value, second = scalars[index + 1].value
            if (127462...127487).contains(first), (127462...127487).contains(second),
               let a = UnicodeScalar(first - 127397), let b = UnicodeScalar(second - 127397) {
                let code = String(a) + String(b)
                if codes.contains(code) { return code }
            }
        }
        return nil
    }
}
