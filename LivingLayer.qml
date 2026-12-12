import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Hyprland
import "scene"
import "Model.js" as Model

// The living layer: one click-through window per screen on the Bottom layer
// -- above Omarchy's own wallpaper, below every window -- that shows the
// hour's frame with a slow drift and long crossfades (motion mode), or only
// the weather over the wallpaper (overlay mode), plus a quiet caption.
//
// It only displays files bin/bing-wallpaper wrote (scene.json and the frames
// it names); every image operation stays in bash. It shows only while the
// wallpaper on screen is the scene's own frame: pick another wallpaper and
// it steps aside within seconds. It stops animating on a screen while a
// window, a fullscreen app or a special workspace covers it.
//
// The parts inside each window are plain QtQuick (scene/), so they can be
// rendered and looked at without Quickshell; this file is the Quickshell
// shell around them.
Item {
  id: root

  // Parsed scene.json (Service.qml watches the file).
  property var scene: ({})

  readonly property var conf: scene && scene.layer ? scene.layer : ({})
  readonly property string background: scene && scene.background ? String(scene.background) : ""
  readonly property string frame: scene && scene.frame ? String(scene.frame) : ""
  readonly property bool motion: conf.motion === true
  readonly property bool wanted: !!scene && scene.enabled === true && conf.enabled === true
                                 && background !== "" && (!motion || frame !== "")

  // When the same hour's frame is rendered again (the weather changed, an AI
  // frame arrived), the path stays the same; this changes instead.
  readonly property string revision: {
    if (!scene) return ""
    // The script's own frame signature, when it writes one.
    if (typeof scene.revision === "string" && scene.revision !== "") return scene.revision
    var w = scene.weather || {}
    var sun = scene.sun || {}
    return [String(scene.engine || ""), String(sun.phase || ""), String(w.sky || ""),
            Number(w.cover || 0).toFixed(2), Number(w.intensity || 0).toFixed(2)].join(" ")
  }

  // The hour's thumbnail, for the weather to take its colours from; the
  // frame itself when there is none.
  readonly property string thumbnail: {
    var day = scene && Array.isArray(scene.day) ? scene.day : []
    var name = frame.slice(frame.lastIndexOf("/") + 1)
    for (var i = day.length - 1; i >= 0; i--) {
      var t = day[i] && day[i].thumb ? String(day[i].thumb) : ""
      if (name !== "" && t.slice(t.lastIndexOf("/") + 1) === name) return t
    }
    return frame
  }

  // The Bing market the scene's picture was fetched for: the middle of its
  // id ("20261210-en-US-CheshireDeer"), which the script builds from the
  // market setting. "" when the id does not say.
  readonly property string market: {
    var id = scene && typeof scene.imageId === "string" ? scene.imageId : ""
    var m = /^[0-9]*-([a-z]{2}-[A-Z]{2})-/.exec(id)
    return m ? m[1] : ""
  }

  // The panel's rule (Model.resolveUnits), so the caption and the panel never
  // disagree: "auto" is °F for the en-US market and °C for every other.
  readonly property string units: Model.resolveUnits(conf.units, market)

  // 0 at night, 1 by day, eased through civil twilight.
  readonly property real daylight: {
    var e = Number(scene && scene.sun ? scene.sun.elevation : 30)
    return isFinite(e) ? Math.max(0, Math.min(1, (e + 6) / 14)) : 1
  }

  function amount(v) {
    var n = Number(v)
    return isFinite(n) ? Math.max(0, Math.min(1, n)) : 0
  }

  // ---- Is the wallpaper on screen ours?
  //
  // QML cannot resolve a symlink, so a short readlink does, every few
  // seconds while the layer is wanted: Omarchy's current-background link
  // (the state one, then the config one -- the same order the script
  // checks) must point at scene.background. One miss is forgiven, because at
  // the hour the link moves to the new frame a moment before scene.json says
  // so; two in a row hide the layer.

  readonly property string stateHome: {
    var xdg = Quickshell.env("XDG_STATE_HOME")
    return xdg && String(xdg) !== "" ? String(xdg) : Quickshell.env("HOME") + "/.local/state"
  }
  readonly property string configHome: {
    var xdg = Quickshell.env("XDG_CONFIG_HOME")
    return xdg && String(xdg) !== "" ? String(xdg) : Quickshell.env("HOME") + "/.config"
  }
  readonly property var links: [root.stateHome + "/omarchy/current/background",
                                root.configHome + "/omarchy/current/background"]

  property string current: ""
  property int misses: 0
  property int probeIndex: 0
  property bool shown: false
  // Windows exist while shown and while they fade out.
  property bool alive: false

  function probe() {
    if (owner.running) return
    root.probeIndex = 0
    runProbe()
  }

  function runProbe() {
    if (owner.running) return
    owner.out = ""
    owner.command = ["/usr/bin/readlink", "-e", "--", root.links[root.probeIndex]]
    owner.running = true
  }

  function probed() {
    var path = owner.out
    if (path === "" && root.probeIndex + 1 < root.links.length) {
      root.probeIndex++
      runProbe()
      return
    }
    root.current = path
    evaluate()
  }

  function evaluate() {
    if (!root.wanted) {
      root.misses = 0
      root.shown = false
      return
    }
    if (root.current !== "" && root.current === root.background) {
      root.misses = 0
      root.shown = true
      return
    }
    root.misses++
    if (!root.shown || root.misses >= 2) root.shown = false
  }

  // What the link said before the layer was last wanted may be stale: when
  // it is wanted again, it shows only once a fresh look agrees.
  onWantedChanged: {
    if (wanted) root.current = ""
    evaluate()
    if (wanted) probe()
  }
  onBackgroundChanged: { misses = 0; probe() }
  onShownChanged: {
    if (shown) {
      reap.stop()
      alive = true
    } else {
      reap.restart()
    }
  }

  Process {
    id: owner
    property string out: ""
    clearEnvironment: true
    environment: ({})
    stdout: SplitParser {
      onRead: function(line) { if (owner.out === "") owner.out = String(line).trim() }
    }
    // Decide after the event loop has delivered any last output.
    onExited: Qt.callLater(root.probed)
  }

  Timer {
    interval: 5000
    running: root.wanted
    repeat: true
    triggeredOnStart: true
    onTriggered: root.probe()
  }

  Timer {
    id: reap
    interval: 1600
    repeat: false
    onTriggered: if (!root.shown) root.alive = false
  }

  // ---- One window per screen

  Variants {
    model: root.alive ? Quickshell.screens : []

    PanelWindow {
      id: win
      required property var modelData

      screen: modelData
      color: "transparent"
      exclusionMode: ExclusionMode.Ignore
      anchors {
        top: true
        bottom: true
        left: true
        right: true
      }
      // An empty input region: every click goes to what is below.
      mask: Region {}

      WlrLayershell.layer: WlrLayer.Bottom
      WlrLayershell.namespace: "bing-living"
      WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

      // Covered: a fullscreen app or any window on this monitor's workspace,
      // or a special workspace open over it. Nothing moves then (the drift,
      // the weather), but the hour's frame and the caption's clock still
      // change: the gaps between tiled windows, or around a floating one,
      // show them. Only a fullscreen window hides the layer outright, and
      // only then does it stop drawing altogether.
      readonly property var monitor: {
        Hyprland.monitors.values.length   // re-resolve when monitors change
        return Hyprland.monitorFor(win.modelData)
      }
      readonly property var workspace: monitor ? monitor.activeWorkspace : null
      property bool specialOpen: false
      readonly property bool hidden: !!workspace && workspace.hasFullscreen === true
      readonly property bool covered: hidden || specialOpen
                                      || (!!workspace && !!workspace.toplevels && workspace.toplevels.values.length > 0)
      readonly property bool paused: covered

      function applyUpdates() {
        // updatesEnabled exists from Quickshell 0.3.0 on.
        if ("updatesEnabled" in win) win.updatesEnabled = !win.hidden
      }
      onHiddenChanged: applyUpdates()
      Component.onCompleted: {
        applyUpdates()
        content.revealed = true
      }

      Connections {
        target: Hyprland
        function onRawEvent(event) {
          if (event.name !== "activespecialv2") return
          // WORKSPACEID,WORKSPACENAME,MONNAME; an empty name means closed.
          var args = event.parse(3)
          if (!win.monitor || String(args[2]) !== String(win.monitor.name)) return
          win.specialOpen = String(args[1]) !== ""
        }
      }

      // The slow clock behind the drift, the fog and the stars: 20 steps a
      // second, only while something uses it and the screen is uncovered.
      property real clock: 0
      property real lastTick: 0
      readonly property bool ticking: !win.paused && (root.motion || root.amount(root.conf.stars) > 0
                                                      || root.amount(root.conf.fog) > 0)
      Timer {
        interval: 50
        repeat: true
        running: win.ticking
        onRunningChanged: if (running) win.lastTick = Date.now()
        onTriggered: {
          var now = Date.now()
          win.clock += Math.min(0.25, Math.max(0, (now - win.lastTick) / 1000))
          win.lastTick = now
        }
      }

      readonly property real pixelRatio: Number(modelData.devicePixelRatio) > 0 ? Number(modelData.devicePixelRatio) : 1

      Item {
        id: content
        anchors.fill: parent
        property bool revealed: false
        opacity: revealed && root.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 1400; easing.type: Easing.InOutSine } }

        SceneView {
          id: view
          anchors.fill: parent
          visible: root.motion
          source: root.motion ? root.frame : ""
          revision: root.revision
          motion: root.motion
          paused: win.paused
          time: win.clock
          sourceSize: Qt.size(Math.round(win.modelData.width * win.pixelRatio),
                              Math.round(win.modelData.height * win.pixelRatio))
        }

        HeatHaze {
          anchors.fill: parent
          source: view
          heat: root.motion ? root.amount(root.conf.heat) : 0
          horizon: root.scene && isFinite(Number(root.scene.horizon)) ? Number(root.scene.horizon) : 0.4
          paused: win.paused
          time: win.clock
          stageScale: view.stageScale
          stageY: view.stageY
        }

        WeatherLayer {
          anchors.fill: parent
          rain: root.amount(root.conf.rain)
          snow: root.amount(root.conf.snow)
          fog: root.amount(root.conf.fog)
          lightning: root.conf.lightning === true
          stars: root.amount(root.conf.stars)
          wind: Number(root.conf.wind) || 0
          skyMask: root.scene && root.scene.skyMask ? String(root.scene.skyMask) : ""
          horizon: root.scene && isFinite(Number(root.scene.horizon)) ? Number(root.scene.horizon) : 0.4
          daylight: root.daylight
          picture: root.thumbnail
          paused: win.paused
          time: win.clock
          stageScale: root.motion ? view.stageScale : 1
          stageX: root.motion ? view.stageX : 0
          stageY: root.motion ? view.stageY : 0
        }

        Caption {
          visible: root.conf.caption === true
          x: Math.round(parent.width * 0.032)
          y: parent.height - height - Math.round(parent.height * 0.048)
          unit: Math.max(0.75, parent.height / 1080)
          scene: root.scene
          units: root.units
          paused: win.hidden
        }
      }
    }
  }
}
