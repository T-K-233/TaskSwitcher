import Foundation

public struct MRUList<Element: Hashable & Sendable>: Sendable, Equatable {
    public private(set) var items: [Element]

    public init(_ items: [Element] = []) {
        var seen = Set<Element>()
        self.items = items.filter { seen.insert($0).inserted }
    }

    public mutating func touch(_ element: Element) {
        items.removeAll { $0 == element }
        items.insert(element, at: 0)
    }

    public mutating func remove(_ element: Element) {
        items.removeAll { $0 == element }
    }

    public func sorted<T>(_ values: [T], by key: (T) -> Element) -> [T] {
        let rank = Dictionary(items.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return values.enumerated()
            .sorted { a, b in
                let ra = rank[key(a.element)] ?? Int.max
                let rb = rank[key(b.element)] ?? Int.max
                return ra != rb ? ra < rb : a.offset < b.offset
            }
            .map(\.element)
    }
}
