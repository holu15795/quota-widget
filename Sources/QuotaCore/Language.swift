import Foundation

/// The interface language. Every phrase is written in both languages side by side so none is missed.
public enum Language: String, CaseIterable, Sendable {
    case en, vi

    /// Follows the Mac's first language; anything other than Vietnamese becomes English.
    public init(preferred: [String]) {
        self = preferred.first?.hasPrefix("vi") == true ? .vi : .en
    }

    public func text(vi: String, en: String) -> String { self == .vi ? vi : en }
}
