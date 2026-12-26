// Внешние команды lifecycle через PATH: defaults, plutil, launchctl
// и helper настройки. Через PATH — чтобы изолированные тесты гоняли
// бинарь на стабах, а не на живой системе. Не запустившаяся команда —
// launched=false, имя называет вызывающий.

import Darwin
import Foundation

struct ToolResult {
  var launched: Bool
  var exitCode: Int32
  var stdout: String
  var stderr: String
  var timedOut: Bool = false
}

enum ToolLocation {
  case found(String)
  case blocked
  case missing
}

/// Первый существующий файл в PATH решает: исполняемый — запуск,
/// нет — команда не запустится (стаб без бита +x не пропускаем к
/// настоящему бинарнику дальше по PATH).
func locateTool(_ name: String) -> ToolLocation {
  let pathEnv = ProcessInfo.processInfo.environment["PATH"] ?? ""
  let fm = FileManager.default
  for entry in pathEnv.split(separator: ":", omittingEmptySubsequences: false) {
    let dir = entry.isEmpty ? "." : String(entry)
    let candidate = standardizedAbsolute(dir + "/" + name)
    var isDir = ObjCBool(false)
    if fm.fileExists(atPath: candidate, isDirectory: &isDir) {
      if !isDir.boolValue && fm.isExecutableFile(atPath: candidate) {
        return .found(candidate)
      }
      return .blocked
    }
  }
  return .missing
}

final class PipeDataBox {
  private var data = Data()
  private let lock = NSLock()
  func append(_ chunk: Data) {
    lock.lock()
    data.append(chunk)
    lock.unlock()
  }
  func snapshot() -> Data {
    lock.lock()
    defer { lock.unlock() }
    return data
  }
}

func drainPipe(_ handle: FileHandle, into box: PipeDataBox) {
  while true {
    let chunk = handle.readData(ofLength: 8192)
    if chunk.isEmpty { break }
    box.append(chunk)
  }
}

/// Запуск с конкурентным чтением stdout/stderr и таймаутом 60 с:
/// многословный или зависший процесс не вешает start/stop под flock.
func runExecutable(_ path: String, _ args: [String]) -> ToolResult {
  let proc = Process()
  proc.executableURL = URL(fileURLWithPath: path)
  proc.arguments = args
  let outPipe = Pipe()
  let errPipe = Pipe()
  proc.standardOutput = outPipe
  proc.standardError = errPipe
  do {
    try proc.run()
  } catch {
    return ToolResult(launched: false, exitCode: 1, stdout: "", stderr: "")
  }
  let outBox = PipeDataBox()
  let errBox = PipeDataBox()
  let outThread = Thread { drainPipe(outPipe.fileHandleForReading, into: outBox) }
  let errThread = Thread { drainPipe(errPipe.fileHandleForReading, into: errBox) }
  outThread.start()
  errThread.start()
  let deadline = Date().addingTimeInterval(60)
  while proc.isRunning && Date() < deadline {
    Thread.sleep(forTimeInterval: 0.05)
  }
  var timedOut = false
  if proc.isRunning {
    timedOut = true
    proc.terminate()
    let grace = Date().addingTimeInterval(2)
    while proc.isRunning && Date() < grace {
      Thread.sleep(forTimeInterval: 0.05)
    }
    if proc.isRunning {
      kill(proc.processIdentifier, SIGKILL)
    }
  }
  proc.waitUntilExit()
  let joinDeadline = Date().addingTimeInterval(2)
  while Date() < joinDeadline && (!outThread.isFinished || !errThread.isFinished) {
    Thread.sleep(forTimeInterval: 0.02)
  }
  let code: Int32 = proc.terminationReason == .exit ? proc.terminationStatus : 1
  return ToolResult(
    launched: true,
    exitCode: timedOut ? 1 : code,
    stdout: String(data: outBox.snapshot(), encoding: .utf8) ?? "",
    stderr: String(data: errBox.snapshot(), encoding: .utf8) ?? "",
    timedOut: timedOut
  )
}

func runTool(_ name: String, _ args: [String]) -> ToolResult {
  switch locateTool(name) {
  case .found(let path):
    return runExecutable(path, args)
  case .blocked, .missing:
    return ToolResult(launched: false, exitCode: 1, stdout: "", stderr: "")
  }
}

func runHelperExecutable(_ helper: String, _ args: [String]) -> ToolResult {
  let candidate: String
  if helper.hasPrefix("/") {
    candidate = helper
  } else if helper.contains("/") {
    candidate = standardizedAbsolute(helper)
  } else if let found = findExecutableInPATH(helper) {
    candidate = found
  } else {
    candidate = standardizedAbsolute(helper)
  }
  guard isExecutableRegularFile(candidate) else {
    return ToolResult(launched: false, exitCode: 1, stdout: "", stderr: "")
  }
  return runExecutable(candidate, args)
}

struct DefaultsRead {
  var launched: Bool
  var exitCode: Int32
  var text: String
}

func readDefaults() -> DefaultsRead {
  let r = runTool("defaults", ["read", "com.apple.HIToolbox", "AppleFnUsageType"])
  return DefaultsRead(launched: r.launched && !r.timedOut, exitCode: r.exitCode, text: trimmed(r.stdout))
}

/// Значение для сравнения в опросах: код != 0 — ключа нет, мусор — мимо.
func pollValue(of read: DefaultsRead) -> FnUsage {
  if read.exitCode != 0 { return .unset }
  if let n = Int(read.text) { return .value(n) }
  return .value(-999_999)
}

func readCurrentPreflight() throws -> FnUsage {
  let read = readDefaults()
  guard read.launched else {
    throw lcError("defaults command failed to launch while reading AppleFnUsageType")
  }
  if read.exitCode != 0 { return .unset }
  guard let n = Int(read.text), (0...3).contains(n) else {
    throw lcError("current AppleFnUsageType is invalid: \(read.text)")
  }
  return .value(n)
}

/// Опрос чтения до 5 попыток с паузой 1 с; успех сразу — без задержки.
func pollEquals(_ expected: FnUsage) -> Bool {
  for attempt in 1...5 {
    let read = readDefaults()
    if read.launched && pollValue(of: read) == expected {
      return true
    }
    if attempt < 5 {
      Thread.sleep(forTimeInterval: 1)
    }
  }
  return false
}

func runHelperSet(_ helper: String, _ value: Int) throws {
  let r = runHelperExecutable(helper, ["set", String(value)])
  guard r.launched else {
    throw lcError("helper \(helper) failed to launch while setting AppleFnUsageType=\(value)")
  }
  guard !r.timedOut else {
    throw lcError("helper timed out while setting AppleFnUsageType=\(value)")
  }
  guard r.exitCode == 0 else {
    let detail = trimmed(r.stderr)
    throw lcError("helper failed to set AppleFnUsageType=\(value)" + (detail.isEmpty ? "" : ": \(detail)"))
  }
}

func guiDomain() -> String {
  "gui/\(getuid())"
}

func serviceDomain(_ ctx: LifecycleContext) -> String {
  guiDomain() + "/" + ctx.label
}

struct PrintResult {
  var launched: Bool
  var loaded: Bool
  var hasPid: Bool
}

func launchctlPrint(_ ctx: LifecycleContext) -> PrintResult {
  let r = runTool("launchctl", ["print", serviceDomain(ctx)])
  return PrintResult(
    launched: r.launched && !r.timedOut,
    loaded: r.launched && !r.timedOut && r.exitCode == 0,
    hasPid: r.stdout.contains("pid =")
  )
}

func bootoutOldForStart(_ ctx: LifecycleContext) throws {
  let r = runTool("launchctl", ["bootout", serviceDomain(ctx)])
  guard r.launched else {
    throw lcError("launchctl command failed to launch while removing the old agent")
  }
  // Незагруженный label: код != 0 — норма, старого агента нет.
}

func bootstrapWithRetry(_ ctx: LifecycleContext) throws {
  var detail = ""
  for attempt in 1...2 {
    let r = runTool("launchctl", ["bootstrap", guiDomain(), ctx.plistPath])
    guard r.launched else {
      throw lcError("launchctl bootstrap failed: launchctl command failed to launch")
    }
    if r.exitCode == 0 { return }
    detail = trimmed(r.stderr)
    if attempt == 1 {
      _ = runTool("launchctl", ["bootout", serviceDomain(ctx)])
      Thread.sleep(forTimeInterval: 1)
    }
  }
  throw lcError("launchctl bootstrap failed" + (detail.isEmpty ? "" : ": \(detail)"))
}

func waitForPid(_ ctx: LifecycleContext) throws -> Bool {
  for attempt in 1...10 {
    let printed = launchctlPrint(ctx)
    guard printed.launched else {
      throw lcError("launchctl bootstrap failed: launchctl command failed to launch")
    }
    if printed.loaded && printed.hasPid {
      return true
    }
    if attempt < 10 {
      Thread.sleep(forTimeInterval: 0.2)
    }
  }
  return false
}

