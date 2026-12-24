public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    private let components: [Int]

    public init?(_ text: String) {
        let number = text.hasPrefix("v") ? text.dropFirst() : text[...]
        let parts = number.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard parts.allSatisfy({ $0 != nil && $0! >= 0 }) else { return nil }
        components = parts.compactMap { $0 }
    }

    public var description: String { components.map(String.init).joined(separator: ".") }

    public static func == (left: AppVersion, right: AppVersion) -> Bool {
        !(left < right) && !(right < left)
    }

    public static func < (left: AppVersion, right: AppVersion) -> Bool {
        for index in 0..<max(left.components.count, right.components.count) {
            let (leftPart, rightPart) = (left.component(index), right.component(index))
            if leftPart != rightPart { return leftPart < rightPart }
        }
        return false
    }

    private func component(_ index: Int) -> Int {
        index < components.count ? components[index] : 0
    }
}
