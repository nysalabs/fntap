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
usage: fntap [start|stop|--help|-h|--version|--check|--debug]

  (no arguments)  run the agent in the foreground
  start           save the current Globe setting once, set it to 3 and start the LaunchAgent
  stop            restore the saved Globe setting, stop the agent and remove its plist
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
  private var holdPoll = HoldPoll()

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
      // Чужой модификатор уже зажат на момент 🌐 — тап грязный с самого начала.
      // Только ⌘ ⌥ ⌃ ⇧; Caps Lock (.capsLock) и прочие флаги не считаются.
      let foreign = NSEvent.ModifierFlags([.command, .option, .control, .shift])
      let otherHeld = !event.modifierFlags.intersection(foreign).isEmpty
      if otherHeld {
        debugLog("other modifier already held at globe down")
      }
      decider.fnDown(at: event.timestamp, otherModifiersHeld: otherHeld)
      startPolling()
    } else {
      // Финальная проба до решения: событие между последним тиком и
      // отпусканием тоже может отменить тап.
      pollOnce(final: true)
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
    let decision = decider.fnUp(at: t, context: context)
    switch decision {
    case .none:
      debugLog("decision none (usage=\(usage.display) current=\(current ?? "unknown"))")
    case .switchNext:
      debugLog("decision switchNext from \(current ?? "unknown")")
    case .revert(let to):
      debugLog("decision revert to \(to)")
    }
    applyDecision(decision, current: current, layouts: layouts,
                  select: { selectLayout(id: $0) },
                  log: { self.log($0) })
  }

  // Опрос «секунд с последнего события» на время удержания 🌐: сравнение
  // фактического возраста с ожидаемым от baseline в HoldPoll. Работает без
  // TCC и без перехвата событий; глобальный keyDown-монитор — только подстраховка.
  private func eventAges() -> [String: Double] {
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
    // Baseline сразу, в обработчике нажатия 🌐: события до 🌐 уже учтены
    // возрастом и чужими не считаются, своя 179 у момента 🌐 отсекается
    // в HoldPoll по метке события.
    holdPoll.start(at: ProcessInfo.processInfo.systemUptime, ages: eventAges())
    let timer = Timer(timeInterval: 0.02, repeats: true) { [weak self] _ in
      self?.pollOnce(final: false)
    }
    RunLoop.main.add(timer, forMode: .common)
    pollTimer = timer
  }

  private func pollOnce(final: Bool) {
    let now = ProcessInfo.processInfo.systemUptime
    // Poll зовёт otherKeyDown(keyCode: 0) только после классификации HoldPoll:
    // событие после baseline дальше допуска, что исключает собственную 179
    // у нажатия и отпускания 🌐 (её метка ≈ момент 🌐, не позже baseline+tol).
    for name in holdPoll.foreign(at: now, ages: eventAges(), final: final) {
      debugLog("poll detected \(name) during globe hold final=\(final)")
      if name == "keyDown" {
        decider.otherKeyDown(at: now)
      } else {
        decider.mouseDown(at: now)
      }
    }
  }

  private func stopPolling() {
    pollTimer?.invalidate()
    pollTimer = nil
    holdPoll = HoldPoll()
  }
}

func runCheck() -> Int32 {
  let rendered = renderCheck(
    version: fntapVersion,
    layouts: enabledKeyboardLayoutIDs(),
    current: currentLayoutID(),
    usage: readAppleFnUsageType()
  )
  for line in rendered.lines {
    writeStdout(line)
  }
  return rendered.ready ? 0 : 1
}

enum CLIParse {
  case agent(debug: Bool)
  case start
  case stop
  case help
  case version
  case check
  case error(String)
}

func parseCLI(_ args: [String]) -> CLIParse {
  guard let only = args.first else { return .agent(debug: false) }
  if args.count > 1 {
    return .error("fntap: unexpected argument: \(args[1])")
  }
  switch only {
  case "start": return .start
  case "stop": return .stop
  case "--help", "-h": return .help
  case "--version": return .version
  case "--check": return .check
  case "--debug": return .agent(debug: true)
  default:
    if only.hasPrefix("-") {
      return .error("fntap: unknown option: \(only)")
    }
    return .error("fntap: unexpected argument: \(only)")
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
case .start:
  exitCode = runStartCommand()
case .stop:
  exitCode = runStopCommand()
case .agent(let debug):
  let agent = Agent(debug: debug)
  agent.run()
  exitCode = 0
case .error(let message):
  writeStderr(message)
  exitCode = 2
}
exit(exitCode)
