import Foundation
#if canImport(Carbon)
import Carbon
#endif

public struct KeyboardLayout: Sendable {
    let latin: [Character: Character]
    private let coords: [UInt8: (Double, Double)]
    public static let qwerty = KeyboardLayout(mapping: [:])

    /// Characters produced by the active layout, keyed to the same physical US key.
    public init(mapping: [Character: Character]) {
        latin = mapping.filter { $0.key != $0.value }
        // Unchanged keys use the US table. Remove displaced labels before
        // assigning the coordinates of the characters the layout produces.
        var changed: [UInt8: (Double, Double)] = [:]
        for (ch, us) in latin where ch.asciiValue != nil {
            if let byte = us.asciiValue { changed[byte] = (-10, -10) }
        }
        for (ch, us) in latin {
            if let byte = ch.asciiValue, let physical = us.asciiValue {
                changed[byte] = Self.positions[Int(physical)]
            }
        }
        coords = changed
    }

    public func remapToLatin(_ text: String) -> String? {
        guard !latin.isEmpty else { return nil }
        let result = String(text.lowercased().map { latin[$0] ?? $0 })
        return result == text.lowercased() ? nil : result
    }

    private static let positions: [(Double, Double)] = {
        var result = Array(repeating: (-10.0, -10.0), count: 128)
        for (y, row) in ["`1234567890-=", "qwertyuiop[]\\", "asdfghjkl;'", "zxcvbnm,./"].enumerated() {
            for (x, byte) in row.utf8.enumerated() {
                result[Int(byte)] = (Double(x) + [-1, 0.25, 0.5, 1][y], Double(y))
            }
        }
        return result
    }()

    public func keyDistance(_ a: UInt8, _ b: UInt8) -> Double {
        if a == b { return 0 }
        guard a < 128, b < 128 else { return 1 }
        let p = coords[a] ?? Self.positions[Int(a)], q = coords[b] ?? Self.positions[Int(b)]
        guard p.1 >= 0, q.1 >= 0 else { return 1 }
        let dx = p.0 - q.0, dy = p.1 - q.1
        return dx * dx + dy * dy <= 1.65 ? 0.4 : 1
    }

    @MainActor public static var current: KeyboardLayout {
        #if canImport(Carbon)
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return .qwerty }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return .qwerty }
        defer { withExtendedLifetime((source, data)) {} }
        let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
        let codes: [UInt16] = [12,13,14,15,17,16,32,34,31,35,33,30,0,1,2,3,5,4,38,40,37,41,39,6,7,8,9,11,45,46,43,47,44,50,18,19,20,21,23,22,26,28,25,29,27,24,42]
        var mapping: [Character: Character] = [:]
        for (code, us) in zip(codes, "qwertyuiop[]asdfghjkl;'zxcvbnm,./`1234567890-=\\") {
            var dead: UInt32 = 0, count = 0
            var chars = [UniChar](repeating: 0, count: 8)
            let status = UCKeyTranslate(layout, code, UInt16(kUCKeyActionDown), 0, UInt32(LMGetKbdType()),
                                        OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, chars.count, &count, &chars)
            guard status == noErr, count > 0, count <= chars.count else { continue }
            let text = String(decoding: chars.prefix(count), as: UTF16.self)
            if text.count == 1, let ch = text.first, ch != us { mapping[ch] = us }
        }
        return KeyboardLayout(mapping: mapping)
        #else
        return .qwerty
        #endif
    }
}
