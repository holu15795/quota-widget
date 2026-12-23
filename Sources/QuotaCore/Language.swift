import Foundation

/// Ngôn ngữ giao diện. Mỗi câu chữ viết cả hai thứ tiếng cạnh nhau để không sót câu nào.
public enum Language: String, CaseIterable, Sendable {
    case en, vi

    /// Theo ngôn ngữ đầu tiên của máy; không phải tiếng Việt thì dùng tiếng Anh.
    public init(preferred: [String]) {
        self = preferred.first?.hasPrefix("vi") == true ? .vi : .en
    }

    public func text(vi: String, en: String) -> String { self == .vi ? vi : en }
}
