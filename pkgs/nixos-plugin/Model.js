.pragma library

// Bound and sanitize untrusted text before handing it to shared Omarchy UI
// controls (Button, WidgetButton tooltips) whose internal Text format is not
// owned by this plugin.
function plainSafe(value, maxLen) {
  var cap = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 240
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/[\0\r\n]+/g, " ")
  s = s.replace(/</g, "\uFF1C").replace(/>/g, "\uFF1E").replace(/&/g, "\uFF06")
  if (s.length > cap) s = s.slice(0, cap - 1) + "…"
  return s
}

function clampString(value, maxLen) {
  var cap = (typeof maxLen === "number" && maxLen > 0) ? maxLen : 512
  var s = String(value === undefined || value === null ? "" : value)
  s = s.replace(/\0/g, "")
  if (s.length > cap) s = s.slice(0, cap - 1) + "…"
  return s
}

function emptyStatus() {
  return {
    nixosVersion: "",
    kernelVersion: "",
    currentGeneration: 0,
    bootedGeneration: 0,
    profileGeneration: 0,
    rebootRequired: false,
    rebootReason: "",
    flakeDir: "",
    deploying: false,
    cominActive: false,
    cominDeploying: false,
    hasCustomApply: false,
    hasCustomUpdate: false,
    hasCustomPackageInstall: false,
    acknowledgedEpochMs: 0,
    lastRun: {
      action: "",
      state: "idle",
      exitCode: 0,
      startedEpochMs: 0,
      finishedEpochMs: 0,
      logTail: []
    },
    generations: []
  }
}

function parseStatus(rawJson) {
  var base = emptyStatus()
  if (!rawJson) return base
  var parsed = null
  try {
    parsed = JSON.parse(String(rawJson))
  } catch (e) {
    return base
  }
  if (!parsed || typeof parsed !== "object") return base

  base.nixosVersion = clampString(parsed.nixosVersion || "", 80)
  base.kernelVersion = clampString(parsed.kernelVersion || "", 80)
  base.currentGeneration = Math.max(0, Math.floor(Number(parsed.currentGeneration) || 0))
  base.bootedGeneration = Math.max(0, Math.floor(Number(parsed.bootedGeneration) || 0))
  base.profileGeneration = Math.max(0, Math.floor(Number(parsed.profileGeneration) || 0))
  base.rebootRequired = parsed.rebootRequired === true
  base.rebootReason = clampString(parsed.rebootReason || "", 32)
  base.flakeDir = clampString(parsed.flakeDir || "", 300)
  base.deploying = parsed.deploying === true
  base.cominActive = parsed.cominActive === true
  base.cominDeploying = parsed.cominDeploying === true
  base.hasCustomApply = parsed.hasCustomApply === true
  base.hasCustomUpdate = parsed.hasCustomUpdate === true
  base.hasCustomPackageInstall = parsed.hasCustomPackageInstall === true
  base.acknowledgedEpochMs = Math.max(0, Number(parsed.acknowledgedEpochMs) || 0)

  if (parsed.lastRun && typeof parsed.lastRun === "object") {
    var lr = parsed.lastRun
    var st = String(lr.state || "idle")
    if (st !== "idle" && st !== "running" && st !== "succeeded" && st !== "failed") st = "idle"
    var rawTail = Array.isArray(lr.logTail) ? lr.logTail.slice(-12) : []
    var tail = []
    for (var i = 0; i < rawTail.length; i++) {
      tail.push(clampString(rawTail[i], 240))
    }
    base.lastRun = {
      action: clampString(lr.action || "apply", 32),
      state: st,
      exitCode: Math.floor(Number(lr.exitCode) || 0),
      startedEpochMs: Math.max(0, Number(lr.startedEpochMs) || 0),
      finishedEpochMs: Math.max(0, Number(lr.finishedEpochMs) || 0),
      logTail: tail
    }
  }

  if (Array.isArray(parsed.generations)) {
    var gens = []
    var limit = Math.min(parsed.generations.length, 6)
    for (var j = 0; j < limit; j++) {
      var g = parsed.generations[j]
      if (!g || typeof g !== "object") continue
      gens.push({
        number: Math.max(0, Math.floor(Number(g.number) || 0)),
        isoDate: clampString(g.isoDate || "", 40),
        nixosVersion: clampString(g.nixosVersion || "", 64),
        isCurrent: g.isCurrent === true,
        isBooted: g.isBooted === true,
        isNextBoot: g.isNextBoot === true
      })
    }
    base.generations = gens
  }

  return base
}

function isUnreadSuccess(status) {
  if (!status || !status.lastRun) return false
  var lr = status.lastRun
  return lr.state === "succeeded"
    && lr.finishedEpochMs > 0
    && lr.finishedEpochMs > (Number(status.acknowledgedEpochMs) || 0)
}

function isUnreadFailure(status) {
  if (!status || !status.lastRun) return false
  var lr = status.lastRun
  return lr.state === "failed"
    && lr.finishedEpochMs > 0
    && lr.finishedEpochMs > (Number(status.acknowledgedEpochMs) || 0)
}
