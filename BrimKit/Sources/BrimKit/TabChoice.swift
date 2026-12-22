/// Which of the notch's tabs are shown, always in the same order. At least one stays.
public struct TabChoice<Tab: Hashable & Sendable>: Equatable, Sendable {
    public let all: [Tab]
    public private(set) var hidden: Set<Tab>

    public init(all: [Tab], hidden: Set<Tab> = []) {
        self.all = all
        // Something else may have saved a list with every tab in it.
        self.hidden = all.allSatisfy(hidden.contains) ? [] : hidden.intersection(all)
    }

    public var shown: [Tab] { all.filter { !hidden.contains($0) } }
    public func shows(_ tab: Tab) -> Bool { !hidden.contains(tab) }
    /// Whether it may be switched off: not when it's the only one left.
    public func canHide(_ tab: Tab) -> Bool { shown != [tab] }

    public mutating func set(_ tab: Tab, shown: Bool) {
        if shown { hidden.remove(tab) } else if canHide(tab) { hidden.insert(tab) }
    }

    /// The tab a swipe leads to; nil at either end.
    public func step(from tab: Tab, by step: Int) -> Tab? {
        guard let i = shown.firstIndex(of: tab), shown.indices.contains(i + step) else { return nil }
        return shown[i + step]
    }

    /// The tab itself, or when it's hidden, the next one along, or else the last one before it.
    public func nearest(to tab: Tab) -> Tab {
        guard !shows(tab), let i = all.firstIndex(of: tab) else { return tab }
        return all[i...].first(where: shows) ?? all[..<i].last(where: shows) ?? tab
    }
}
