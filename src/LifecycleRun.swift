// Команды start/stop: последовательность фаз по контракту (preflight,
// lock, снимок, plist, helper, bootstrap) и восстановление снимка.
// Успешные строки stdout печатаются только после всех фаз.

import Darwin
import Foundation

func runStartCommand() -> Int32 {
  do {
    let ctx = makeLifecycleContext()
    let helper = try findHelper(resolvedDir: ctx.resolvedDir)
    let current = try readCurrentPreflight()
    _ = try readSnapshot(at: ctx.snapPath)
    try validateExistingPlist(ctx)
    let lock = try acquireLock(ctx)
    defer { _ = lock.fd }
    if try readSnapshot(at: ctx.snapPath) == nil {
      try atomicWrite(text: current.display + "\n", to: ctx.snapPath, what: "snapshot")
    }
    let tmpPlist = try preparePlistTmp(ctx)
    do {
      try runHelperSet(helper, 3)
      guard pollEquals(.value(3)) else {
        throw lcError("AppleFnUsageType did not become 3 after helper set 3")
      }
    } catch {
      try? FileManager.default.removeItem(atPath: tmpPlist)
      throw error
    }
    if rename(tmpPlist, ctx.plistPath) != 0 {
      try? FileManager.default.removeItem(atPath: tmpPlist)
      throw lcError("cannot replace LaunchAgent plist: \(ctx.plistPath)")
    }
    try bootoutOldForStart(ctx)
    try bootstrapWithRetry(ctx)
    guard try waitForPid(ctx) else {
      throw lcError("launchctl bootstrap did not start the agent (no pid in launchctl print)")
    }
    writeStdout("started: \(ctx.canonicalPath)")
    writeStdout("LaunchAgent: \(ctx.plistPath)")
    writeStdout("AppleFnUsageType: 3")
    return 0
  } catch let error as LifecycleError {
    writeStderr(error.message)
    return 1
  } catch {
    writeStderr("fntap: \(error)")
    return 1
  }
}

func restoreUnset() throws {
  let r = runTool("defaults", ["delete", "com.apple.HIToolbox", "AppleFnUsageType"])
  guard r.launched else {
    throw lcError("defaults command failed to launch while deleting AppleFnUsageType")
  }
  guard r.exitCode == 0 else {
    let detail = trimmed(r.stderr)
    throw lcError("defaults delete failed for AppleFnUsageType" + (detail.isEmpty ? "" : ": \(detail)"))
  }
  guard pollEquals(.unset) else {
    throw lcError("AppleFnUsageType is still set after defaults delete")
  }
}

func removeFileIfExists(_ path: String, _ what: String) throws {
  guard FileManager.default.fileExists(atPath: path) else { return }
  do {
    try FileManager.default.removeItem(atPath: path)
  } catch {
    throw lcError("cannot remove \(what): \(path)")
  }
}

struct StopStateUnderLock {
  var snapshot: FnUsage?
  var printed: PrintResult
  var plistExists: Bool
}

/// Снимок, состояние launchd и plist под lock: до-lock картина могла устареть.
func rereadStopState(_ ctx: LifecycleContext) throws -> StopStateUnderLock {
  let current = try readSnapshot(at: ctx.snapPath)
  let printedNow = launchctlPrint(ctx)
  guard printedNow.launched else {
    throw lcError("launchctl command failed to launch while checking the agent")
  }
  let plistExistsNow = FileManager.default.fileExists(atPath: ctx.plistPath)
  return StopStateUnderLock(snapshot: current, printed: printedNow, plistExists: plistExistsNow)
}

/// Восстановление настройки из снимка; возвращает текст второй строки stdout.
func restoreStopValue(_ ctx: LifecycleContext, _ value: FnUsage) throws -> String {
  switch value {
  case .unset:
    try restoreUnset()
    return "unset"
  case .value(let n):
    let helper = try findHelper(resolvedDir: ctx.resolvedDir)
    try runHelperSet(helper, n)
    guard pollEquals(.value(n)) else {
      throw lcError("AppleFnUsageType did not become \(n) after helper restore")
    }
    return String(n)
  }
}

func runStopCommand() -> Int32 {
  do {
    let ctx = makeLifecycleContext()
    let snapshot = try readSnapshot(at: ctx.snapPath)
    let plistExists = FileManager.default.fileExists(atPath: ctx.plistPath)
    let printed = launchctlPrint(ctx)
    guard printed.launched else {
      throw lcError("launchctl command failed to launch while checking the agent")
    }
    // Быстрый выход без lock — только в девственном HOME (каталога снимка
    // нет, STOP-4); иначе решение «not running» принимаем под lock ниже.
    if snapshot == nil && !plistExists && !printed.loaded
        && !FileManager.default.fileExists(atPath: ctx.snapDir) {
      writeStdout("not running")
      return 0
    }
    let lock = try acquireLock(ctx)
    defer { _ = lock.fd }
    let state = try rereadStopState(ctx)
    let current = state.snapshot
    if current == nil && !state.plistExists && !state.printed.loaded {
      writeStdout("not running")
      return 0
    }
    var resultText = "unchanged"
    if let value = current {
      resultText = try restoreStopValue(ctx, value)
    }
    if state.printed.loaded {
      let r = runTool("launchctl", ["bootout", serviceDomain(ctx)])
      guard r.launched else {
        throw lcError("launchctl command failed to launch while removing the agent")
      }
      guard r.exitCode == 0 else {
        let detail = trimmed(r.stderr)
        throw lcError("launchctl bootout failed" + (detail.isEmpty ? "" : ": \(detail)"))
      }
    }
    try removeFileIfExists(ctx.plistPath, "plist")
    if current != nil {
      try removeFileIfExists(ctx.snapPath, "snapshot")
    }
    writeStdout("stopped: \(ctx.label)")
    writeStdout("AppleFnUsageType: \(resultText)")
    return 0
  } catch let error as LifecycleError {
    writeStderr(error.message)
    return 1
  } catch {
    writeStderr("fntap: \(error)")
    return 1
  }
}
