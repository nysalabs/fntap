// Включённые клавиатурные раскладки через публичный Text Input Sources API
// и чтение системной настройки Globe-клавиши. Только чтение настройки:
// значение пишется только в uninstall.sh --restore-fn по снимку установки.

import Carbon
import Foundation

private func keyboardLayoutSources() -> [TISInputSource] {
  let props = [
    kTISPropertyInputSourceIsEnabled: kCFBooleanTrue!,
    kTISPropertyInputSourceType: kTISTypeKeyboardLayout!,
  ] as CFDictionary
  let list = TISCreateInputSourceList(props, false).takeRetainedValue() as NSArray
  var sources: [TISInputSource] = []
  for case let source as TISInputSource in list {
    sources.append(source)
  }
  return sources
}

private func sourceID(_ source: TISInputSource) -> String? {
  guard let raw = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
    return nil
  }
  return Unmanaged<CFString>.fromOpaque(raw).takeUnretainedValue() as String
}

func enabledKeyboardLayoutIDs() -> [String] {
  keyboardLayoutSources().compactMap(sourceID)
}

func currentLayoutID() -> String? {
  guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
    return nil
  }
  return sourceID(current)
}

func nextLayoutID(after current: String, in layouts: [String]) -> String? {
  guard layouts.count >= 2, let index = layouts.firstIndex(of: current) else {
    return nil
  }
  return layouts[(index + 1) % layouts.count]
}

/// Выбор раскладки по id. Ошибка — false; вызывающий пишет в лог и не падает.
func selectLayout(id: String) -> Bool {
  guard let source = keyboardLayoutSources().first(where: { sourceID($0) == id }) else {
    return false
  }
  return TISSelectInputSource(source) == 0
}

/// Текущее значение AppleFnUsageType из com.apple.HIToolbox.
/// Недоступно или ключа нет — .unset.
func readAppleFnUsageType() -> FnUsage {
  guard let raw = CFPreferencesCopyAppValue(
    "AppleFnUsageType" as CFString,
    "com.apple.HIToolbox" as CFString
  ) else {
    return .unset
  }
  let value = raw
  if let number = value as? NSNumber {
    return .value(number.intValue)
  }
  if let text = value as? String, let n = Int(text) {
    return .value(n)
  }
  return .unset
}
