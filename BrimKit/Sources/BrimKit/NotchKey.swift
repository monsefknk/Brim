/// What the keyboard does in the notch once ⌃⌥B has opened it.
public enum NotchKey: Equatable, Sendable {
    case previousTab, nextTab, tab(Int), playPause, close

    /// - Parameters:
    ///   - code: the key's position on the keyboard, the same in every language.
    ///   - typing: a note is being written, so only Escape is taken.
    ///   - modified: ⌘, ⌥ or ⌃ is held; those belong to other shortcuts.
    public static func action(code: UInt16, typing: Bool, modified: Bool) -> NotchKey? {
        if modified { return nil }
        if code == 53 { return .close }
        if typing { return nil }
        switch code {
        case 123: return .previousTab
        case 124: return .nextTab
        case 49: return .playPause
        default: return digits.firstIndex(of: code).map(NotchKey.tab)
        }
    }

    /// 1 to 9 on the top row.
    private static let digits: [UInt16] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
}
