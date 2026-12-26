// Чистая машина состояний одиночного/двойного тапа 🌐 (Fn).
// Время и окружение (настройка, раскладки, текущая) инжектируются вызывающим:
// здесь нет часов, sleep'а и системных вызовов.

enum FnUsage: Equatable {
  case value(Int)
  case unset

  var isDictationMode: Bool {
    if case .value(3) = self { return true }
    return false
  }

  var display: String {
    switch self {
    case .value(let n): return String(n)
    case .unset: return "unset"
    }
  }
}

struct TapContext {
  var fnUsage: FnUsage
  var enabledLayouts: [String]
  var currentLayout: String?
}

enum TapDecision: Equatable {
  case none
  case switchNext
  case revert(to: String)
}

/// Предупреждение о настройке ≠ 3 — один раз на значение; значение 3
/// сбрасывает память, чтобы возврат к прежнему плохому значению предупредил снова.
struct FnUsageWarner {
  private var warned: FnUsage?

  mutating func shouldWarn(for usage: FnUsage) -> Bool {
    if usage.isDictationMode {
      warned = nil
      return false
    }
    if warned == usage { return false }
    warned = usage
    return true
  }
}

struct TapDecider {
  static let maxHoldSeconds = 0.65
  static let doubleTapWindowSeconds = 0.40
  private static let epsilon = 1e-9

  private var pressStart: Double?
  private var pressDirty = false
  private var pressIsRevertCandidate = false
  private var pressOriginal: String?
  private var pressPlaced: String?

  private var pendingOriginal: String?
  private var pendingPlaced: String?
  private var pendingUpTime: Double?

  private mutating func clearPending() {
    pendingOriginal = nil
    pendingPlaced = nil
    pendingUpTime = nil
  }

  /// Нажатие 🌐. Повторное нажатие без отпускания игнорируется (дедуп flagsChanged).
  mutating func fnDown(at t: Double) {
    guard pressStart == nil else { return }
    pressStart = t
    pressDirty = false
    pressIsRevertCandidate = false
    pressOriginal = nil
    pressPlaced = nil
    if let up = pendingUpTime, let original = pendingOriginal, let placed = pendingPlaced {
      if t >= up && t - up <= Self.doubleTapWindowSeconds + Self.epsilon {
        pressIsRevertCandidate = true
        pressOriginal = original
        pressPlaced = placed
      } else {
        clearPending()
      }
    }
  }

  /// Отпускание 🌐 — единственная точка решения.
  mutating func fnUp(at t: Double, context: TapContext) -> TapDecision {
    guard let start = pressStart else { return .none }
    let dirty = pressDirty
    let candidate = pressIsRevertCandidate
    let original = pressOriginal
    let placed = pressPlaced
    pressStart = nil
    pressDirty = false
    pressIsRevertCandidate = false
    pressOriginal = nil
    pressPlaced = nil

    let holdOK = t >= start && t - start <= Self.maxHoldSeconds + Self.epsilon
    if dirty || !holdOK {
      clearPending()
      return .none
    }
    guard context.fnUsage.isDictationMode,
          context.enabledLayouts.count >= 2,
          let current = context.currentLayout,
          context.enabledLayouts.contains(current),
          let index = context.enabledLayouts.firstIndex(of: current)
    else {
      clearPending()
      return .none
    }
    let next = context.enabledLayouts[(index + 1) % context.enabledLayouts.count]

    if candidate, let original = original, let placed = placed,
       current == placed, context.enabledLayouts.contains(original) {
      clearPending()
      return .revert(to: original)
    }

    pendingOriginal = current
    pendingPlaced = next
    pendingUpTime = t
    return .switchNext
  }

  /// Другая клавиша после 🌐 отменяет тап. Системная клавиша 179 — не «другая».
  mutating func otherKeyDown(at t: Double, keyCode: UInt16 = 0) {
    guard keyCode != 179 else { return }
    if pressStart != nil { pressDirty = true }
  }

  /// Чужой модификатор (⌘ ⌥ ⌃ ⇧), нажатый после 🌐, отменяет тап.
  mutating func otherModifierDown(at t: Double) {
    if pressStart != nil { pressDirty = true }
  }

  /// Кнопка мыши после 🌐 отменяет тап.
  mutating func mouseDown(at t: Double) {
    if pressStart != nil { pressDirty = true }
  }

  /// Caps Lock тапу не мешает.
  mutating func capsLockChanged(at t: Double) {
    // Намеренно без действия.
  }
}
