import QtQuick
import Quickshell
import Quickshell.Io

// Headless half of the plugin: keeps today's Bing image (and the generated
// "Bing" theme) current by running bin/bing-wallpaper on a schedule. The
// script is idempotent and cheap when nothing changed, so ticking every
// fifteen minutes costs nothing and survives suspend/resume and offline
// stretches without any extra bookkeeping. A fetch also puts the living
// scene's frame for this hour on screen, so the hour turning is one more
// reason to tick.
//
// It also hosts the living layer (LivingLayer.qml), which only displays what
// the script wrote to scene.json, and starts the scene's AI pass beside the
// queue when scene.json asks for one.
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null
  property var manifest: null

  readonly property string script: String(Qt.resolvedUrl("bin/bing-wallpaper")).replace(/^file:\/\//, "")
  readonly property bool busy: process.running
  // The AI pass runs for minutes at a time and is not what `busy` means.
  readonly property bool aheadBusy: ahead.running

  readonly property string stateHome: {
    var xdg = Quickshell.env("XDG_STATE_HOME")
    return xdg && String(xdg) !== "" ? String(xdg) : Quickshell.env("HOME") + "/.local/state"
  }

  // Parsed scene.json, written by bin/bing-wallpaper; {} when missing or
  // unreadable.
  property var scene: ({})

  // The execution boundary lives in Exec.qml: absolute interpreter, explicit
  // environment, and `timeout` owning the process group so a job's children
  // cannot outlive it. Read that file for the why.
  readonly property Exec exec: Exec {}

  property string lastOutput: ""
  property int lastExitCode: 0

  // One script invocation at a time. Anything asked for while it runs is
  // queued and started when it exits; a forced fetch is never downgraded by a
  // plain one that arrives after it.
  property var pending: null

  function run(args) {
    if (process.running) {
      var plainFetch = args.length === 1 && args[0] === "fetch"
      var plainScene = args.length === 1 && args[0] === "scene"
      var pendingScene = root.pending !== null && root.pending.length === 1 && root.pending[0] === "scene"
      // Every job ends with the scene sync, so a scene request only waits
      // when nothing else does; a plain fetch outranks only a waiting scene.
      if (plainScene) {
        if (root.pending === null) root.pending = args
      } else if (!(plainFetch && root.pending !== null && !pendingScene)) {
        root.pending = args
      }
      return
    }
    process.command = exec.command(script, exec.jobDeadline, args)
    process.running = true
  }

  function fetch(force) {
    run(force ? ["fetch", "--force"] : ["fetch"])
  }

  // Switch to an archived picture: a date (YYYY-MM-DD), an archive id, or
  // N days ago. The theme follows, exactly as for the daily change.
  function apply(when) {
    if (when === undefined || when === null || String(when) === "") return
    run(["apply", String(when)])
  }

  // `bing-wallpaper open [when]` re-checks the link against the bing.com
  // allowlist before it reaches a browser, so the panel never has to.
  function openStory(when) {
    exec.detached(script, exec.actionDeadline,
                  when === undefined || when === null || String(when) === "" ? ["open"] : ["open", String(when)])
  }

  // The panel's Wallpapers button. Only ever the plugin's own folder.
  function openBackgrounds() {
    exec.detached(script, exec.actionDeadline, ["backgrounds"])
  }

  // The living scene's AI pass (scene bible, keyframes ahead of need). It
  // can take minutes, so it runs in its own process beside the queue and
  // never holds up a fetch; the script's own locks keep the two apart where
  // they touch. One at a time.
  function startAhead() {
    if (ahead.running) return
    ahead.command = exec.command(script, exec.aheadDeadline, ["scene", "--ahead"])
    ahead.running = true
  }

  // After a queued job, scene.json may ask for the AI pass; the file is
  // re-read first so the answer is the one that job wrote.
  property bool aheadAfterLoad: false

  function parseScene(text) {
    try {
      var parsed = JSON.parse(text)
      return parsed && typeof parsed === "object" && !Array.isArray(parsed) ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }

  function sceneLoaded() {
    if (!root.aheadAfterLoad) return
    root.aheadAfterLoad = false
    if (root.scene.wantsAhead === true) root.startAhead()
  }

  Process {
    id: process
    clearEnvironment: true
    environment: root.exec.environment
    stderr: StdioCollector {
      waitForEnd: true
      // The script caps its own stderr well below this; the guard is here so a
      // helper that somehow writes past it still cannot grow this buffer.
      onStreamFinished: root.lastOutput = String(text || "").trim().slice(0, 8192)
    }
    onExited: function(exitCode) {
      root.lastExitCode = exitCode
      // 124 is timeout(1) reporting that the deadline was reached; 137 is the
      // KILL that follows when the job ignored the TERM.
      if (exitCode === 124 || exitCode === 137)
        console.warn("bing-wallpaper: job exceeded its " + root.exec.jobDeadline + "s deadline and was terminated")
      else if (exitCode !== 0 && root.lastOutput !== "")
        console.warn("bing-wallpaper: " + root.lastOutput)
      if (root.pending !== null) {
        var next = root.pending
        root.pending = null
        Qt.callLater(function() { root.run(next) })
      }
      root.aheadAfterLoad = true
      sceneFile.reload()
    }
  }

  Process {
    id: ahead
    clearEnvironment: true
    environment: root.exec.environment
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.lastAheadOutput = String(text || "").trim().slice(0, 8192)
    }
    onExited: function(exitCode) {
      if (exitCode === 124 || exitCode === 137)
        console.warn("bing-wallpaper: the AI pass exceeded its " + root.exec.aheadDeadline + "s deadline and was terminated")
      else if (exitCode !== 0 && root.lastAheadOutput !== "")
        console.warn("bing-wallpaper: " + root.lastAheadOutput)
    }
  }

  property string lastAheadOutput: ""

  FileView {
    id: sceneFile
    path: root.stateHome + "/bing-wallpaper/scene.json"
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: {
      root.scene = root.parseScene(text())
      root.sceneLoaded()
    }
    onLoadFailed: {
      root.scene = ({})
      root.aheadAfterLoad = false
    }
  }

  // The weather and the frame over the wallpaper, on every screen. Loaded
  // rather than declared, so that if this shell's Quickshell cannot build it
  // (a missing module, an older version), the fetch timers, the queue and the
  // IPC above still work and the hourly wallpaper carries on without it.
  Loader {
    id: livingLayer
    source: "LivingLayer.qml"
    onLoaded: item.scene = Qt.binding(function () { return root.scene })
    onStatusChanged: {
      if (status === Loader.Error)
        console.warn("bing-wallpaper: the living layer could not be loaded; the hourly wallpaper carries on without it")
    }
  }

  // Drifts the screensaver's camera between ttfx effects; see
  // `bing-wallpaper parallax`. The script blocks on Hyprland's event socket
  // until a screensaver window opens, so keeping it alive costs nothing. If it
  // ever dies it is brought back after a pause. No deadline -- it is meant to
  // run for the session -- but it goes through `timeout` all the same, for the
  // process group that makes shutdown reach its children.
  Process {
    id: parallax
    clearEnvironment: true
    environment: root.exec.environment
    command: root.exec.command(root.script, 0, ["parallax"])
    running: true
    onExited: parallaxRestart.restart()
  }

  Timer {
    id: parallaxRestart
    interval: 30000
    repeat: false
    onTriggered: parallax.running = true
  }

  // Going away is not a reason to leave a download or a theme build running.
  // TERM reaches the whole process group through `timeout`, which escalates to
  // KILL on its own after --kill-after if anything in there ignores it.
  Component.onDestruction: {
    parallaxRestart.stop()
    if (parallax.running) parallax.signal(15)
    if (process.running) process.signal(15)
    if (ahead.running) ahead.signal(15)
  }

  // Let the shell finish coming up before the first run; theme application
  // restarts terminals and re-tints apps, which is rude mid-login.
  Timer {
    interval: 8000
    running: true
    repeat: false
    onTriggered: root.fetch(false)
  }

  Timer {
    interval: 15 * 60 * 1000
    running: true
    repeat: true
    onTriggered: root.fetch(false)
  }

  // The living scene changes on the hour. A minute timer that remembers the
  // last hour it saw catches the turn within a minute, and also the
  // hours a suspend skipped (the first tick after resume sees a new hour).
  property string lastHour: ""

  // The script's frames turn on UTC epoch hours, which in some time zones
  // (India, Nepal, Newfoundland) fall at :30 or :45 local, and which a
  // daylight-saving change never repeats.
  function hourKey() {
    return String(Math.floor(Date.now() / 3600000))
  }

  Component.onCompleted: root.lastHour = root.hourKey()

  Timer {
    interval: 60 * 1000
    running: true
    repeat: true
    onTriggered: {
      var key = root.hourKey()
      if (key === root.lastHour) return
      root.lastHour = key
      root.fetch(false)
    }
  }

  // omarchy-shell io.github.chrisandtre.bing-wallpaper fetch | refresh | open | apply <when> | scene | ahead
  IpcHandler {
    target: "io.github.chrisandtre.bing-wallpaper"

    function fetch(): void { root.fetch(false) }
    function refresh(): void { root.fetch(true) }
    function open(): void { root.openStory("") }
    function apply(when: string): void { root.apply(when) }
    // Put this hour's living-scene frame on screen now.
    function scene(): void { root.run(["scene"]) }
    // Start the scene's AI pass now (no-op while one runs).
    function ahead(): void { root.startAhead() }
  }
}
