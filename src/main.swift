// FnTap: агент одиночного тапа 🌐 и CLI.
//
// Агент пассивно слушает flagsChanged (клавиша Fn, keyCode 63) глобальным
// монитором и на чистом одиночном тапе переключает следующую включённую
// клавиатурную раскладку через TIS. События не перехватываются и не
// подавляются: Fn-сочетания и системная диктовка видят те же нажатия.

import AppKit
import Foundation

let fntapVersion = "0.1.0"

func writeStdout(_ text: String) {
  // Лог недоступен (диск полон, файл закрыт) — агент продолжает работу.
  try? FileHandle.standardOutput.write(contentsOf: Data((text + "\n").utf8))
}

func writeStderr(_ text: String) {
  try? FileHandle.standardError.write(contentsOf: Data((text + "\n").utf8))
}

let helpText = """
usage: fntap [--help|-h|--version|--check|--debug]

  (no arguments)  run the agent in the foreground
  --debug         run the agent, events and decisions to stderr
  --check         print layouts, current layout and AppleFnUsageType; exit 0 only when ready
  --version       print version
  --help, -h      print this help
"""

final class Agent {
  private let debugEnabled: Bool
  private var decider = TapDecider()
  private var warner = FnUsageWarner()
  private var monitorTokens: [Any?] = []
  private var pollTimer: Timer?
  private var previousAges: [String: TimeInterval] = [:]

  init(debug: Bool) {
    debugEnabled = debug
  }

  private func log(_ message: String) {
    writeStdout("fntap: \(message)")
  }

  private func debugLog(_ message: String) {
    if debugEnabled {
      writeStderr("fntap: debug: \(message)")
    }
  }

  func run() {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    log("started")
    if debugEnabled {
      writeStderr("fntap: debug: agent started")
    }

    let flags = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
      self?.handleFlagsChanged(event)
    }
    monitorTokens.append(flags)
    // Вторичные сигналы: если система их доставляет без разрешений, отметим
    // нажатие как грязное; если нет — молчат, и работает опрос ниже.
    monitorTokens.append(NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
      guard event.keyCode != 179, !event.isARepeat else { return }
      self?.debugLog("keyDown keyCode=\(event.keyCode) while globe held")
      self?.decider.otherKeyDown(at: event.timestamp, keyCode: event.keyCode)
    })
    monitorTokens.append(NSEvent.addGlobalMonitorForEvents(
      matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
    ) { [weak self] event in
      self?.debugLog("mouseDown type=\(event.type.rawValue) while globe held")
      self?.decider.mouseDown(at: event.timestamp)
    })

    app.run()
  }

  private func handleFlagsChanged(_ event: NSEvent) {
    if event.keyCode == 57 { // Caps Lock тапу не мешает.
      debugLog("capsLock flagsChanged")
      decider.capsLockChanged(at: event.timestamp)
      return
    }
    guard event.keyCode == 63 else {
      handleOtherModifier(event)
      return
    }
    if event.modifierFlags.contains(.function) {
      debugLog("globe down t=\(event.timestamp)")
      decider.fnDown(at: event.timestamp)
      startPolling()
    } else {
      stopPolling()
      debugLog("globe up t=\(event.timestamp)")
      decide(at: event.timestamp)
    }
  }

  private func handleOtherModifier(_ event: NSEvent) {
    let flags = event.modifierFlags
    let pressed: Bool
    switch event.keyCode {
    case 56, 60: pressed = flags.contains(.shift)
    case 59, 62: pressed = flags.contains(.control)
    case 58, 61: pressed = flags.contains(.option)
    case 54, 55: pressed = flags.contains(.command)
    default: pressed = false
    }
    if pressed {
      debugLog("other modifier down keyCode=\(event.keyCode)")
      decider.otherModifierDown(at: event.timestamp)
    }
  }

  private func decide(at t: Double) {
    let usage = readAppleFnUsageType()
    if warner.shouldWarn(for: usage) {
      log("warning: AppleFnUsageType is \(usage.display), expected 3 (Start Dictation - Press Globe Twice); layout switching disabled")
    }
    let layouts = enabledKeyboardLayoutIDs()
    let current = currentLayoutID()
    let context = TapContext(fnUsage: usage, enabledLayouts: layouts, currentLayout: current)
    switch decider.fnUp(at: t, context: context) {
    case .none:
      debugLog("decision none (usage=\(usage.display) current=\(current ?? "unknown"))")
    case .switchNext:
      debugLog("decision switchNext from \(current ?? "unknown")")
      switchToNext(from: current, layouts: layouts)
    case .revert(let to):
      debugLog("decision revert to \(to)")
      if !selectLayout(id: to) {
        log("error: TISSelectInputSource failed for \(to)")
      }
    }
  }

  private func switchToNext(from current: String?, layouts: [String]) {
    guard let current = current, let next = nextLayoutID(after: current, in: layouts) else {
      log("error: no next layout (current=\(current ?? "unknown") layouts=\(layouts.count))")
      return
    }
    if selectLayout(id: next) {
      debugLog("switched \(current) -> \(next)")
    } else {
      log("error: TISSelectInputSource failed for \(next)")
    }
  }

  // Опрос «секунд с последнего события» на время удержания 🌐: сброс возраста
  // события означает, что клавиша или кнопка мыши нажата уже после 🌐.
  // Работает без TCC и без перехвата событий.
  private func eventAges() -> [String: TimeInterval] {
    func age(_ type: CGEventType) -> TimeInterval {
      CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: type)
    }
    return [
      "keyDown": age(.keyDown),
      "leftMouseDown": age(.leftMouseDown),
      "rightMouseDown": age(.rightMouseDown),
      "otherMouseDown": age(.otherMouseDown),
    ]
  }

  private func startPolling() {
    stopPolling()
    // Пустая база: первая проба на следующем тике станет базовой без детекта.
    // Системная клавиша, порождённая самим нажатием Fn, так не отменяет тап.
    previousAges = [:]
    let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
      self?.pollOnce()
    }
    RunLoop.main.add(timer, forMode: .common)
    pollTimer = timer
  }

  private func pollOnce() {
    let now = ProcessInfo.processInfo.systemUptime
    let ages = eventAges()
    if previousAges.isEmpty {
      previousAges = ages
      return
    }
    for (name, ageNow) in ages {
      guard let before = previousAges[name], ageNow < before - 0.005 else { continue }
      debugLog("poll detected \(name) during globe hold")
      if name == "keyDown" {
        decider.otherKeyDown(at: now)
      } else {
        decider.mouseDown(at: now)
      }
    }
    previousAges = ages
  }

  private func stopPolling() {
    pollTimer?.invalidate()
    pollTimer = nil
    previousAges = [:]
  }
}

func runCheck() -> Int32 {
  let layouts = enabledKeyboardLayoutIDs()
  let current = currentLayoutID()
  let usage = readAppleFnUsageType()
  let ready = usage.isDictationMode && layouts.count >= 2
  writeStdout("version: \(fntapVersion)")
  writeStdout("layouts: \(layouts.isEmpty ? "none" : layouts.joined(separator: ", "))")
  writeStdout("current: \(current ?? "unknown")")
  writeStdout("AppleFnUsageType: \(usage.display)")
  writeStdout("required: 3 (Start Dictation - Press 🌐 Twice)")
  writeStdout("ready: \(ready ? "yes" : "no")")
  if !ready {
    writeStdout("hint: open System Settings → Keyboard and set Press 🌐 key to Start Dictation (Press 🌐 Twice); enable at least two keyboard layouts")
  }
  return ready ? 0 : 1
}

enum CLIParse {
  case agent(debug: Bool)
  case help
  case version
  case check
  case error(String)
}

func parseCLI(_ args: [String]) -> CLIParse {
  let known: Set<String> = ["--help", "-h", "--version", "--check", "--debug"]
  for arg in args {
    if known.contains(arg) { continue }
    if arg.hasPrefix("-") {
      return .error("fntap: unknown option: \(arg)")
    }
    return .error("fntap: unexpected argument: \(arg)")
  }
  if args.count > 1 {
    return .error("fntap: unexpected argument: \(args[1])")
  }
  guard let only = args.first else { return .agent(debug: false) }
  switch only {
  case "--help", "-h": return .help
  case "--version": return .version
  case "--check": return .check
  case "--debug": return .agent(debug: true)
  default: return .agent(debug: false)
  }
}

let parsed = parseCLI(Array(CommandLine.arguments.dropFirst()))
let exitCode: Int32
switch parsed {
case .help:
  writeStdout(helpText)
  exitCode = 0
case .version:
  writeStdout("fntap \(fntapVersion)")
  exitCode = 0
case .check:
  exitCode = runCheck()
case .agent(let debug):
  let agent = Agent(debug: debug)
  agent.run()
  exitCode = 0
case .error(let message):
  writeStderr(message)
  exitCode = 2
}
exit(exitCode)
