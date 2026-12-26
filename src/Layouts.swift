// Включённые клавиатурные раскладки через публичный Text Input Sources API
// и чтение системной настройки Globe-клавиши. Агент только читает настройку;
// значение пишут install.sh (3) и uninstall.sh --restore-fn (снимок).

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

/// Применение решения селектором с инъекцией: ошибка выбора — одна строка
/// в лог через замыкание, без падения. Агент передаёт настоящий TIS-селектор.
func applyDecision(
  _ decision: TapDecision,
  current: String?,
  layouts: [String],
  select: (String) -> Bool,
  log: (String) -> Void
) {
  switch decision {
  case .none:
    break
  case .switchNext:
    guard let current = current, let next = nextLayoutID(after: current, in: layouts) else {
      log("error: no next layout (current=\(current ?? "unknown") layouts=\(layouts.count))")
      return
    }
    if !select(next) {
      log("error: TISSelectInputSource failed for \(next)")
    }
  case .revert(let to):
    if !select(to) {
      log("error: TISSelectInputSource failed for \(to)")
    }
  }
}

/// Чистый рендер `--check`: строки stdout и готовность по инъекции состояния.
func renderCheck(
  version: String,
  layouts: [String],
  current: String?,
  usage: FnUsage
) -> (lines: [String], ready: Bool) {
  let ready = usage.isDictationMode && layouts.count >= 2
  var lines = [
    "version: \(version)",
    "layouts: \(layouts.isEmpty ? "none" : layouts.joined(separator: ", "))",
    "current: \(current ?? "unknown")",
    "AppleFnUsageType: \(usage.display)",
    "required: 3 (Start Dictation - Press 🌐 Twice)",
    "ready: \(ready ? "yes" : "no")",
  ]
  if !ready {
    lines.append("hint: open System Settings → Keyboard and set Press 🌐 key to Start Dictation (Press 🌐 Twice); enable at least two keyboard layouts")
  }
  return (lines, ready)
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
