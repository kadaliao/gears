import Foundation

/// A release number such as 0.4.1. A leading "v" is allowed; pre-releases aren't versions here,
/// because the catalog never lists them.
public struct Version: Comparable, Hashable, Sendable, CustomStringConvertible {
    public let parts: [Int]

    public init?(_ text: String) {
        let digits = text.hasPrefix("v") ? text.dropFirst() : Substring(text)
        var parts: [Int] = []
        for part in digits.split(separator: ".", omittingEmptySubsequences: false) {
            guard !part.isEmpty, part.allSatisfy({ $0.isASCII && $0.isNumber }), let number = Int(part) else { return nil }
            parts.append(number)
        }
        guard !parts.isEmpty else { return nil }
        self.parts = parts
    }

    public init(_ system: OperatingSystemVersion) {
        parts = [system.majorVersion, system.minorVersion, system.patchVersion]
    }

    /// 0.5 and 0.5.0 are the same version.
    private var significant: ArraySlice<Int> {
        var slice = parts[...]
        while slice.count > 1, slice.last == 0 { slice.removeLast() }
        return slice
    }

    public static func == (a: Version, b: Version) -> Bool { a.significant == b.significant }
    public func hash(into hasher: inout Hasher) { hasher.combine(significant) }

    public static func < (a: Version, b: Version) -> Bool {
        a.significant.lexicographicallyPrecedes(b.significant)
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }
}
