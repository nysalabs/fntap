// Состояние команд start/stop: пути, снимок прежнего значения системной
// настройки Globe-клавиши, lock мутирующей фазы и plist LaunchAgent.
// Внешние команды — в LifecycleTools.swift, сами команды — в
// LifecycleRun.swift. Ошибки — LifecycleError с текстом «fntap: ...».

import Darwin
import Foundation

struct LifecycleError: Error {
  let message: String
}

func lcError(_ text: String) -> LifecycleError {
  LifecycleError(message: "fntap: \(text)")
}

func trimmed(_ text: String) -> String {
  text.trimmingCharacters(in: .whitespacesAndNewlines)
}

final class LifecycleLock {
  let fd: Int32
  init(fd: Int32) {
    self.fd = fd
  }
  deinit {
    close(fd)
  }
}

struct LifecycleContext {
  let label: String
  let snapDir: String
  let snapPath: String
  let plistPath: String
  let logDir: String
  let logPath: String
  let canonicalPath: String
  let resolvedDir: String
}

func effectiveLabel() -> String {
  let env = ProcessInfo.processInfo.environment["FNTAP_LABEL"] ?? ""
  return env.isEmpty ? "dev.nysalabs.fntap" : env
}

func lifecycleHome() -> String {
  let env = ProcessInfo.processInfo.environment["HOME"] ?? ""
  return env.isEmpty ? NSHomeDirectory() : env
}

func standardizedAbsolute(_ path: String) -> String {
  let cwd = FileManager.default.currentDirectoryPath
  let joined = path.hasPrefix("/") ? path : cwd + "/" + path
  return URL(fileURLWithPath: joined).standardized.path
}

/// Исполняемый именно файл: каталог с битом x кандидатом не считается.
func isExecutableRegularFile(_ path: String) -> Bool {
  var isDir = ObjCBool(false)
  let fm = FileManager.default
  return fm.fileExists(atPath: path, isDirectory: &isDir)
    && !isDir.boolValue
    && fm.isExecutableFile(atPath: path)
}

func findExecutableInPATH(_ name: String) -> String? {
  let pathEnv = ProcessInfo.processInfo.environment["PATH"] ?? ""
  for entry in pathEnv.split(separator: ":", omittingEmptySubsequences: false) {
    let dir = entry.isEmpty ? "." : String(entry)
    let candidate = standardizedAbsolute(dir + "/" + name)
    if isExecutableRegularFile(candidate) {
      return candidate
    }
  }
  return nil
}

/// Полный путь запущенного файла (без разрешения симлинков) и с разрешением.
func launchedExecutablePaths() -> (unresolved: String, resolved: String) {
  let arg0 = CommandLine.arguments.first ?? "fntap"
  let unresolved: String
  if arg0.hasPrefix("/") {
    unresolved = standardizedAbsolute(arg0)
  } else if arg0.contains("/") {
    unresolved = standardizedAbsolute(arg0)
  } else if let found = findExecutableInPATH(arg0) {
    unresolved = found
  } else {
    unresolved = standardizedAbsolute(arg0)
  }
  let resolved = URL(fileURLWithPath: unresolved).resolvingSymlinksInPath().path
  return (unresolved, resolved)
}

/// Канонический путь для plist: запуск из Cellar даёт стабильный
/// `<prefix>/bin/fntap`, иначе — абсолютный путь запущенного файла.
func canonicalBinaryPath(unresolved: String, resolved: String) -> String {
  let parts = resolved.split(separator: "/").map(String.init)
  guard parts.count >= 5 else { return unresolved }
  let n = parts.count
  guard parts[n - 5] == "Cellar", parts[n - 4] == "fntap",
        parts[n - 2] == "bin", parts[n - 1] == "fntap" else {
    return unresolved
  }
  let prefixParts = Array(parts[0..<(n - 5)])
  let prefix = prefixParts.isEmpty ? "" : "/" + prefixParts.joined(separator: "/")
  return prefix + "/bin/fntap"
}

func makeLifecycleContext() -> LifecycleContext {
  let label = effectiveLabel()
  let home = lifecycleHome()
  let snapDir = home + "/Library/Application Support/FnTap"
  let paths = launchedExecutablePaths()
  return LifecycleContext(
    label: label,
    snapDir: snapDir,
    snapPath: snapDir + "/fn-usage-before",
    plistPath: home + "/Library/LaunchAgents/" + label + ".plist",
    logDir: home + "/Library/Logs/FnTap",
    logPath: home + "/Library/Logs/FnTap/agent.log",
    canonicalPath: canonicalBinaryPath(unresolved: paths.unresolved, resolved: paths.resolved),
    resolvedDir: (paths.resolved as NSString).deletingLastPathComponent
  )
}

func ensureDirectory(_ path: String, _ what: String) throws {
  var isDir = ObjCBool(false)
  if FileManager.default.fileExists(atPath: path, isDirectory: &isDir) {
    if isDir.boolValue { return }
    throw lcError("\(what) exists and is not a directory: \(path)")
  }
  do {
    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: nil)
  } catch {
    throw lcError("cannot create \(what): \(path)")
  }
}

/// Поиск helper по порядку CT-2; env-вариант эксклюзивен, файловые
/// кандидаты засчитываются только исполняемыми файлами (не каталогами).
func findHelper(resolvedDir: String) throws -> String {
  let env = ProcessInfo.processInfo.environment["FNTAP_FNUSAGE_HELPER"] ?? ""
  if !env.isEmpty {
    if isExecutableRegularFile(env) {
      return env
    }
    throw lcError("helper from FNTAP_FNUSAGE_HELPER is not executable: \(env)")
  }
  let candidates = [
    "../libexec/fntap-fnusage",
    "../Helpers/fntap-fnusage",
    "fntap-fnusage",
  ]
  for rel in candidates {
    let path = standardizedAbsolute(resolvedDir + "/" + rel)
    if isExecutableRegularFile(path) {
      return path
    }
  }
  throw lcError("helper fntap-fnusage not found next to the executable (libexec, Helpers, same directory)")
}

func parseSnapshotText(_ text: String) -> FnUsage? {
  let value = trimmed(text)
  if value.isEmpty { return nil }
  if value.contains("\n") || value.contains("\r") { return nil }
  if value == "unset" { return .unset }
  let digits = value.hasPrefix("-") ? String(value.dropFirst()) : value
  guard !digits.isEmpty, digits.allSatisfy({ $0.isNumber }) else { return nil }
  guard let n = Int(value), (0...3).contains(n) else { return nil }
  return .value(n)
}

/// Существующий снимок: nil — файла нет, бросок — битый снимок или каталог.
func readSnapshot(at path: String) throws -> FnUsage? {
  var isDir = ObjCBool(false)
  guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else {
    return nil
  }
  if isDir.boolValue {
    throw lcError("saved AppleFnUsageType snapshot is a directory: \(path)")
  }
  guard let text = try? String(contentsOfFile: path, encoding: .utf8),
        let value = parseSnapshotText(text) else {
    throw lcError("saved AppleFnUsageType snapshot is invalid: \(path)")
  }
  return value
}

func atomicWrite(text: String, to path: String, what: String) throws {
  let tmp = path + ".tmp." + String(getpid())
  do {
    try text.write(toFile: tmp, atomically: false, encoding: .utf8)
  } catch {
    throw lcError("cannot write \(what): \(tmp)")
  }
  if rename(tmp, path) != 0 {
    try? FileManager.default.removeItem(atPath: tmp)
    throw lcError("cannot replace \(what): \(path)")
  }
}

func validateExistingPlist(_ ctx: LifecycleContext) throws {
  guard FileManager.default.fileExists(atPath: ctx.plistPath) else { return }
  let r = runTool("plutil", ["-lint", ctx.plistPath])
  guard r.launched else {
    throw lcError("plutil command failed to launch while checking \(ctx.plistPath)")
  }
  guard r.exitCode == 0 else {
    throw lcError("existing plist does not pass plutil -lint: \(ctx.plistPath)")
  }
  let label: String? = {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: ctx.plistPath)),
          let dict = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let value = dict["Label"] as? String else {
      return nil
    }
    return value
  }()
  guard label == ctx.label else {
    throw lcError("existing plist Label does not match \(ctx.label): \(ctx.plistPath)")
  }
}

func acquireLock(_ ctx: LifecycleContext) throws -> LifecycleLock {
  try ensureDirectory(ctx.snapDir, "snapshot directory")
  let lockPath = ctx.snapDir + "/fn-usage.lock"
  let fd = open(lockPath, O_CREAT | O_RDWR, 0o644)
  guard fd >= 0 else {
    throw lcError("cannot open lock file: \(lockPath)")
  }
  if flock(fd, LOCK_EX | LOCK_NB) != 0 {
    let code = errno
    close(fd)
    if code == EWOULDBLOCK {
      throw lcError("another fntap start/stop is already in progress")
    }
    throw lcError("cannot lock: \(lockPath)")
  }
  return LifecycleLock(fd: fd)
}

func xmlEscape(_ text: String) -> String {
  text
    .replacingOccurrences(of: "&", with: "&amp;")
    .replacingOccurrences(of: "<", with: "&lt;")
    .replacingOccurrences(of: ">", with: "&gt;")
    .replacingOccurrences(of: "\"", with: "&quot;")
    .replacingOccurrences(of: "'", with: "&apos;")
}

func plistText(_ ctx: LifecycleContext) -> String {
  """
  <?xml version="1.0" encoding="UTF-8"?>
  <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
  <plist version="1.0">
  <dict>
    <key>Label</key><string>\(xmlEscape(ctx.label))</string>
    <key>ProgramArguments</key><array><string>\(xmlEscape(ctx.canonicalPath))</string></array>
    <key>RunAtLoad</key><true/>
    <key>KeepAlive</key><true/>
    <key>StandardOutPath</key><string>\(xmlEscape(ctx.logPath))</string>
    <key>StandardErrorPath</key><string>\(xmlEscape(ctx.logPath))</string>
    <key>ProcessType</key><string>Interactive</string>
  </dict>
  </plist>
  """
}

/// Plist-tmp в каталоге LaunchAgents с lint до замены; ошибка убирает tmp.
func preparePlistTmp(_ ctx: LifecycleContext) throws -> String {
  let laDir = (ctx.plistPath as NSString).deletingLastPathComponent
  try ensureDirectory(laDir, "LaunchAgents directory")
  try ensureDirectory(ctx.logDir, "log directory")
  let tmp = ctx.plistPath + ".tmp." + String(getpid())
  do {
    try plistText(ctx).write(toFile: tmp, atomically: false, encoding: .utf8)
  } catch {
    throw lcError("cannot write plist to LaunchAgents directory: \(tmp)")
  }
  let r = runTool("plutil", ["-lint", tmp])
  guard r.launched else {
    try? FileManager.default.removeItem(atPath: tmp)
    throw lcError("plutil command failed to launch while linting the new plist")
  }
  guard r.exitCode == 0 else {
    try? FileManager.default.removeItem(atPath: tmp)
    throw lcError("new plist does not pass plutil -lint: \(tmp)")
  }
  return tmp
}

