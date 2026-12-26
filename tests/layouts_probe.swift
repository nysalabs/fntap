// Независимая TIS-проба для C3: печатает включённые клавиатурные раскладки
// и текущую напрямую через Carbon, без кода продукта. Только чтение.
import Carbon
import Foundation

@main
struct LayoutsProbe {
  static func main() {
    let props = [
      kTISPropertyInputSourceIsEnabled: kCFBooleanTrue!,
      kTISPropertyInputSourceType: kTISTypeKeyboardLayout!,
    ] as CFDictionary
    let list = TISCreateInputSourceList(props, false).takeRetainedValue() as NSArray
    var ids: [String] = []
    for case let source as TISInputSource in list {
      if let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) {
        ids.append(Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String)
      }
    }
    var current = "unknown"
    if let cur = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
       let raw = TISGetInputSourceProperty(cur, kTISPropertyInputSourceID) {
      current = Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
    }
    print("layouts: \(ids.isEmpty ? "none" : ids.joined(separator: ", "))")
    print("current: \(current)")
  }
}
