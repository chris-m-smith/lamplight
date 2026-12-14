import Foundation

/// A value read from a server's answer. A field that is missing, or of another kind, reads as nil and never as an error.
public struct JSON {
    public let value: Any?

    public init(_ value: Any?) {
        self.value = value
    }

    /// Reads an answer. Text that is not JSON gives an empty value.
    public static func parse(_ data: Data) -> JSON {
        JSON(try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    public static func parse(_ text: String) -> JSON {
        parse(Data(text.utf8))
    }

    public subscript(key: String) -> JSON {
        JSON((value as? [String: Any])?[key])
    }

    public var string: String? {
        value as? String
    }

    private var number: NSNumber? {
        value is String ? nil : value as? NSNumber
    }

    /// A whole number. Some servers send numbers as text, so "12" reads as 12.
    public var int: Int? {
        number?.intValue ?? string.flatMap { Int($0) }
    }

    public var double: Double? {
        number?.doubleValue ?? string.flatMap { Double($0) }
    }

    /// True or false. Some servers send 1 and 0, as numbers or as text.
    public var bool: Bool? {
        number?.boolValue ?? string.flatMap { JSON.truth[$0.lowercased()] }
    }

    private static let truth = ["true": true, "1": true, "false": false, "0": false]

    /// Text, or a number written out. Ids arrive either way.
    public var text: String? {
        string ?? number?.stringValue
    }

    public var array: [JSON] {
        (value as? [Any] ?? []).map { JSON($0) }
    }

    /// False for a missing field and for an explicit null.
    public var exists: Bool {
        value != nil && !(value is NSNull)
    }
}

/// Writes a request body. A value that cannot be written gives an empty body.
public func jsonData(_ object: [String: Any]) -> Data {
    (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
}
