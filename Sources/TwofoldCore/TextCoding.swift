import Foundation

/// Reading and writing text files the way they were found: same encoding, same line
/// endings, same byte-order mark. Inside 2fold every line ends with "\n".
public struct TextCoding: Sendable, Equatable {
    public var encoding: String.Encoding
    public var usesCRLF: Bool
    public var hadBOM: Bool

    public init(encoding: String.Encoding = .utf8, usesCRLF: Bool = false, hadBOM: Bool = false) {
        self.encoding = encoding
        self.usesCRLF = usesCRLF
        self.hadBOM = hadBOM
    }

    public static func decode(_ data: Data) -> (text: String, coding: TextCoding) {
        var coding = TextCoding()
        var text: String?
        if data.starts(with: [0xEF, 0xBB, 0xBF]) {
            coding.hadBOM = true
            text = String(data: data.dropFirst(3), encoding: .utf8)
        } else if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            coding.hadBOM = true
            coding.encoding = .utf16
            text = String(data: data, encoding: .utf16)
        } else {
            text = String(data: data, encoding: .utf8)
        }
        if text == nil {
            // Not UTF-8: let Foundation work out the old encoding (Windows Latin, Mac Roman...).
            var converted: NSString?
            var lossy: ObjCBool = false
            let raw = NSString.stringEncoding(
                for: data,
                encodingOptions: [.suggestedEncodingsKey: [String.Encoding.windowsCP1252.rawValue,
                                                            String.Encoding.macOSRoman.rawValue,
                                                            String.Encoding.isoLatin1.rawValue]],
                convertedString: &converted,
                usedLossyConversion: &lossy)
            if raw != 0, let converted {
                text = converted as String
                coding.encoding = String.Encoding(rawValue: raw)
            } else {
                text = String(decoding: data, as: UTF8.self)
            }
        }
        var result = text ?? ""
        // Look at the raw bytes: to Swift, "\r\n" is one character, so contains("\r") misses it.
        if result.utf8.contains(13) {
            coding.usesCRLF = result.range(of: "\r\n") != nil
            result = result.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        }
        return (result, coding)
    }

    public func encode(_ text: String) -> Data {
        let body = usesCRLF ? text.replacingOccurrences(of: "\n", with: "\r\n") : text
        // A file that was in an old encoding moves to UTF-8 the moment it holds a character
        // that encoding can't store (Arabic typed into a Windows Latin file, say).
        let target = body.canBeConverted(to: encoding) ? encoding : .utf8
        var data = body.data(using: target) ?? Data(body.utf8)
        if hadBOM && target == .utf8 { data.insert(contentsOf: [0xEF, 0xBB, 0xBF], at: 0) }
        return data
    }
}
