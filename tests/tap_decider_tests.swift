// Юнит-тесты TapDecider: TD-1…TD-8. Время инжектируется числами, без sleep.
import Foundation

var failures: [String: [String]] = [:]
var order: [String] = []

func check(_ id: String, _ cond: Bool, _ label: String) {
  if !order.contains(id) { order.append(id) }
  if !cond {
    failures[id, default: []].append(label)
    print("  \(id) FAIL: \(label)")
  }
}

let abc = "com.apple.keylayout.ABC"
let ru = "com.apple.keylayout.RussianWin"
let british = "com.apple.keylayout.British"

func ctx(_ usage: FnUsage, _ current: String?, _ layouts: [String] = [abc, ru]) -> TapContext {
  TapContext(fnUsage: usage, enabledLayouts: layouts, currentLayout: current)
}

func tap(_ d: inout TapDecider, _ down: Double, _ up: Double, _ c: TapContext) -> TapDecision {
  d.fnDown(at: down)
  return d.fnUp(at: up, context: c)
}

func runScenarios() {
// TD-1: чистый одиночный тап -> ровно switchNext на отпускании.
do {
  var d = TapDecider()
  check("TD-1", tap(&d, 0.0, 0.10, ctx(.value(3), abc)) == .switchNext, "clean tap switches")
  var d2 = TapDecider()
  check("TD-1", tap(&d2, 5.0, 5.65, ctx(.value(3), ru)) == .switchNext, "hold exactly 0.65s is a tap")
  var d3 = TapDecider()
  check("TD-1", tap(&d3, 5.0, 5.10, ctx(.value(3), abc, [abc, ru, british])) == .switchNext, "three layouts clean tap switches")
}

// TD-2: клавиша/модификатор/мышь при удержании отменяют; до 🌐 не влияют;
// Caps Lock и системная 179 не отменяют.
do {
  var d = TapDecider()
  d.fnDown(at: 0.0); d.otherKeyDown(at: 0.05, keyCode: 14)
  check("TD-2", d.fnUp(at: 0.10, context: ctx(.value(3), abc)) == .none, "other key during hold cancels")
  var dBefore = TapDecider()
  dBefore.otherKeyDown(at: 0.0, keyCode: 14)
  check("TD-2", tap(&dBefore, 1.0, 1.10, ctx(.value(3), abc)) == .switchNext, "key before globe does not cancel")
  var dMod = TapDecider()
  dMod.fnDown(at: 0.0); dMod.otherModifierDown(at: 0.05)
  check("TD-2", dMod.fnUp(at: 0.10, context: ctx(.value(3), abc)) == .none, "other modifier during hold cancels")
  var dMouse = TapDecider()
  dMouse.fnDown(at: 0.0); dMouse.mouseDown(at: 0.05)
  check("TD-2", dMouse.fnUp(at: 0.10, context: ctx(.value(3), abc)) == .none, "mouse during hold cancels")
  var dCaps = TapDecider()
  dCaps.fnDown(at: 0.0); dCaps.capsLockChanged(at: 0.05)
  check("TD-2", dCaps.fnUp(at: 0.10, context: ctx(.value(3), abc)) == .switchNext, "caps lock does not cancel")
  var d179 = TapDecider()
  d179.fnDown(at: 0.0); d179.otherKeyDown(at: 0.05, keyCode: 179)
  check("TD-2", d179.fnUp(at: 0.10, context: ctx(.value(3), abc)) == .switchNext, "system key 179 does not cancel")
  // Грязный второй тап тоже не переключает (пара сбрасывается — см. TD-4).
  var dSecond = TapDecider()
  _ = tap(&dSecond, 0.0, 0.10, ctx(.value(3), abc))
  dSecond.fnDown(at: 0.20); dSecond.otherKeyDown(at: 0.25, keyCode: 14)
  check("TD-2", dSecond.fnUp(at: 0.30, context: ctx(.value(3), ru)) == .none, "dirty second tap neither reverts nor switches")
}

// TD-3: двойной чистый тап в W -> revert к исходной; дальше не уходит (>2 раскладок).
do {
  var d = TapDecider()
  check("TD-3", tap(&d, 0.0, 0.10, ctx(.value(3), abc)) == .switchNext, "first tap switches")
  check("TD-3", tap(&d, 0.50, 0.60, ctx(.value(3), ru)) == .revert(to: abc), "second tap at exactly W reverts")
  var d3 = TapDecider()
  let three = [abc, ru, british]
  _ = tap(&d3, 0.0, 0.10, ctx(.value(3), abc, three))
  check("TD-3", tap(&d3, 0.30, 0.40, ctx(.value(3), ru, three)) == .revert(to: abc), "with 3 layouts double tap does not go to third")
}

// TD-4: границы W, грязный/длинный второй тап сбрасывает пару,
// внешняя смена раскладки отменяет revert.
do {
  var inside = TapDecider()
  _ = tap(&inside, 0.0, 0.10, ctx(.value(3), abc))
  check("TD-4", tap(&inside, 0.49, 0.55, ctx(.value(3), ru)) == .revert(to: abc), "second press at W-0.01 reverts")
  var outside = TapDecider()
  _ = tap(&outside, 0.0, 0.10, ctx(.value(3), abc))
  check("TD-4", tap(&outside, 0.51, 0.60, ctx(.value(3), ru)) == .switchNext, "second press just past W is a new single")
  var dirty = TapDecider()
  _ = tap(&dirty, 0.0, 0.10, ctx(.value(3), abc))
  dirty.fnDown(at: 0.20); dirty.otherModifierDown(at: 0.24)
  check("TD-4", dirty.fnUp(at: 0.28, context: ctx(.value(3), ru)) == .none, "dirty second tap: no revert")
  check("TD-4", tap(&dirty, 0.35, 0.45, ctx(.value(3), ru)) == .switchNext, "after dirty second tap pair was reset, next clean tap switches")
  var longSecond = TapDecider()
  _ = tap(&longSecond, 0.0, 0.10, ctx(.value(3), abc))
  check("TD-4", tap(&longSecond, 0.20, 0.90, ctx(.value(3), ru)) == .none, "second tap held >0.65s: no revert")
  var external = TapDecider()
  let three = [abc, ru, british]
  _ = tap(&external, 0.0, 0.10, ctx(.value(3), abc, three))
  check("TD-4", tap(&external, 0.30, 0.40, ctx(.value(3), british, three)) == .switchNext, "external layout change cancels revert, tap is fresh single")
  var gone = TapDecider()
  _ = tap(&gone, 0.0, 0.10, ctx(.value(3), abc))
  check("TD-4", tap(&gone, 0.30, 0.40, ctx(.value(3), ru, [ru, british])) == .switchNext, "original layout removed from enabled cancels revert")
}

// TD-5: удержание > 0.65 с — не тап; отпускание задним числом не срабатывает.
do {
  var d = TapDecider()
  check("TD-5", tap(&d, 0.0, 0.66, ctx(.value(3), abc)) == .none, "hold 0.66s is not a tap")
  check("TD-5", d.fnUp(at: 0.70, context: ctx(.value(3), abc)) == .none, "stray up after long hold does nothing")
  check("TD-5", tap(&d, 1.0, 1.10, ctx(.value(3), abc)) == .switchNext, "next clean tap still works")
}

// TD-6: повторные flagsChanged одного флага не дают ложного тапа.
do {
  var d = TapDecider()
  d.fnDown(at: 0.0); d.fnDown(at: 0.50)
  check("TD-6", d.fnUp(at: 0.70, context: ctx(.value(3), abc)) == .none, "duplicate down does not reset hold start")
  var d2 = TapDecider()
  d2.fnDown(at: 0.0); d2.fnDown(at: 0.05)
  check("TD-6", d2.fnUp(at: 0.10, context: ctx(.value(3), abc)) == .switchNext, "duplicate down within hold still one tap")
  check("TD-6", d2.fnUp(at: 0.12, context: ctx(.value(3), ru)) == .none, "duplicate up creates no second tap")
  var d3 = TapDecider()
  check("TD-6", d3.fnUp(at: 1.0, context: ctx(.value(3), abc)) == .none, "up without down is nothing")
}

// TD-7: пара расходуется; третий тап — новый одиночный.
do {
  var d = TapDecider()
  _ = tap(&d, 0.0, 0.10, ctx(.value(3), abc))
  check("TD-7", tap(&d, 0.20, 0.30, ctx(.value(3), ru)) == .revert(to: abc), "pair completes with revert")
  check("TD-7", tap(&d, 0.40, 0.50, ctx(.value(3), abc)) == .switchNext, "third tap is a new single, not second revert")
  check("TD-7", tap(&d, 0.60, 0.70, ctx(.value(3), ru)) == .revert(to: abc), "third tap starts a new pair")
}

// TD-8: деградации: настройка ≠3/unset, <2 раскладок, неизвестная текущая,
// предупреждение один раз на значение, внешняя смена отменяет revert.
do {
  var d = TapDecider()
  check("TD-8", tap(&d, 0.0, 0.10, ctx(.value(1), abc)) == .none, "usage 1: no switch")
  var dUnset = TapDecider()
  check("TD-8", tap(&dUnset, 0.0, 0.10, ctx(.unset, abc)) == .none, "usage unset: no switch")
  var dOne = TapDecider()
  check("TD-8", tap(&dOne, 0.0, 0.10, ctx(.value(3), abc, [abc])) == .none, "one layout: no decision")
  var dZero = TapDecider()
  check("TD-8", tap(&dZero, 0.0, 0.10, ctx(.value(3), nil, [])) == .none, "zero layouts: no crash, no decision")
  var dNil = TapDecider()
  check("TD-8", tap(&dNil, 0.0, 0.10, ctx(.value(3), nil)) == .none, "current unknown: no decision")
  var dForeign = TapDecider()
  check("TD-8", tap(&dForeign, 0.0, 0.10, ctx(.value(3), "com.apple.keylayout.X")) == .none, "current not enabled: no decision")
  var w = FnUsageWarner()
  check("TD-8", w.shouldWarn(for: .value(1)) == true, "warn once for value 1")
  check("TD-8", w.shouldWarn(for: .value(1)) == false, "no second warn for same value")
  check("TD-8", w.shouldWarn(for: .unset) == true, "warn for unset as new value")
  check("TD-8", w.shouldWarn(for: .value(3)) == false, "no warn for 3")
  check("TD-8", w.shouldWarn(for: .value(1)) == true, "warn again for 1 after 3")
  var ext = TapDecider()
  let three = [abc, ru, british]
  _ = tap(&ext, 0.0, 0.10, ctx(.value(3), abc, three))
  check("TD-8", tap(&ext, 0.30, 0.40, ctx(.value(3), british, three)) != .revert(to: abc), "external change cancels revert (TD-8)")
}

} // runScenarios

@main
struct TapDeciderTests {
  static func main() {
    runScenarios()
    var errCount = 0
    for id in ["TD-1", "TD-2", "TD-3", "TD-4", "TD-5", "TD-6", "TD-7", "TD-8"] {
      if let f = failures[id], !f.isEmpty {
        print("\(id) err")
        errCount += 1
      } else {
        print("\(id) ok")
      }
    }
    exit(errCount == 0 ? 0 : 1)
  }
}
