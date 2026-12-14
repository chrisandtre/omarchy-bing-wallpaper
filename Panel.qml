import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

// Detail popup under the bar pill: a preview of the picture (this hour's
// living-scene frame of it, when there is one), its title and credit, the
// palette Aether builds from it, the day's frames with their weather, this
// week's other pictures (click one to preview what the theme would become,
// then apply it), quick actions, and the plugin's settings.
Panel {
  id: root
  moduleName: Model.PLUGIN_ID
  ipcTarget: ""
  manageIpc: false

  property var anchorItem: null
  property bool openedFromHotkey: false

  // The bar identifies this popup by the widget mounted in its slot, not by
  // this nested panel (see omarchy.weather for the same arrangement).
  property var hostWidget: null
  readonly property var barIdentity: hostWidget || root

  readonly property var state: hostWidget && hostWidget.state ? hostWidget.state : ({})
  readonly property var archive: hostWidget && hostWidget.archive ? hostWidget.archive : ({})
  readonly property var entries: Model.archiveEntries(archive)
  readonly property bool busy: hostWidget ? hostWidget.busy === true : false
  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property color dim: Qt.darker(foreground, 1.4)
  readonly property color accent: Commons.Color.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // What is on screen, and what the user is looking at. Clicking an archive
  // card previews it in the hero without changing anything; "Use this
  // picture" commits.
  readonly property string currentId: state.imageId ? String(state.imageId) : ""
  property string previewId: ""
  readonly property var previewEntry: previewId !== "" ? Model.findEntry(archive, previewId) : null
  readonly property var shown: previewEntry || Model.findEntry(archive, currentId) || Model.currentEntry(state) || ({})
  readonly property bool previewing: previewEntry !== null && previewEntry.id !== currentId
  readonly property var swatches: Model.swatches(shown.colors)
  readonly property var credit: Model.splitCopyright(shown.copyright)

  onCurrentIdChanged: previewId = ""

  readonly property string market: String(setting("market", "en-US"))
  readonly property string mode: String(setting("mode", "dark"))
  readonly property string extractMode: String(setting("extractMode", "normal"))
  readonly property bool applyTheme: setting("applyTheme", true) !== false && setting("applyTheme", true) !== "false"
  readonly property bool screensaver: setting("screensaver", true) !== false && setting("screensaver", true) !== "false"
  readonly property string screensaverSize: String(setting("screensaverSize", "120x29"))
  readonly property string screensaverStyle: String(setting("screensaverStyle", "auto"))
  readonly property bool screensaverCaption: setting("screensaverCaption", true) !== false && setting("screensaverCaption", true) !== "false"
  readonly property bool screensaverParallax: setting("screensaverParallax", true) !== false && setting("screensaverParallax", true) !== "false"
  readonly property bool lockScreen: setting("lockScreen", false) === true || setting("lockScreen", false) === "true"
  readonly property bool updateCheck: setting("updateCheck", true) !== false && setting("updateCheck", true) !== "false"
  // Parallax only means something for the depth style ("auto" is depth
  // wherever colour works).
  readonly property bool parallaxApplies: screensaverStyle === "auto" || screensaverStyle === "depth"

  // The living scene (scene.json): this hour's frame of today's picture, the
  // sun and weather it was made for, and the day's frames so far. Every string
  // in it came from the network or an AI model, so it is shown as plain text.
  readonly property var scene: hostWidget && hostWidget.scene ? hostWidget.scene : ({})
  readonly property bool sceneOn: setting("scene", true) !== false && setting("scene", true) !== "false"
  readonly property bool sceneLive: sceneOn && Model.sceneLive(scene)
  readonly property string sceneClock: String(setting("sceneClock", "here"))
  readonly property string sceneLocation: String(setting("sceneLocation", "auto"))
  readonly property bool sceneLayer: setting("sceneLayer", true) !== false && setting("sceneLayer", true) !== "false"
  readonly property bool sceneMotion: setting("sceneMotion", true) !== false && setting("sceneMotion", true) !== "false"
  readonly property bool sceneCaption: setting("sceneCaption", true) !== false && setting("sceneCaption", true) !== "false"
  readonly property string aiProvider: String(setting("aiProvider", "auto"))
  readonly property bool aiCritic: setting("aiCritic", true) !== false && setting("aiCritic", true) !== "false"
  readonly property string units: String(setting("units", "auto"))
  // AI paintings a day: the one AI control; 0 (Off) sends nothing anywhere.
  readonly property int aiDailyLimit: Model.aiLimit(setting("aiDailyLimit", Model.AI_LIMIT_DEFAULT))
  readonly property bool aiOn: sceneOn && aiDailyLimit > 0
  readonly property bool aiApplies: aiOn && aiProvider !== "off"
  readonly property bool claudeKey: !!scene.ai && !!scene.ai.keys && scene.ai.keys.anthropic === true
  // scene.json can still describe an earlier picture: the new one's first
  // frame is being made, or could not be. Nothing of it is shown then.
  readonly property bool sceneCurrent: sceneLive && currentId !== "" && String(scene.imageId || "") === currentId
  // The hero shows this hour's frame in place of the original, except while
  // an archive card is previewed.
  readonly property string sceneFrame: !previewing && sceneCurrent ? Model.scenePath(scene.frame) : ""
  // The frame keeps its file name when it is drawn again; this changes.
  readonly property string sceneRevision: sceneCurrent ? Model.sceneRevision(scene) : ""
  readonly property var sceneDay: sceneCurrent ? Model.sceneDay(scene) : []
  readonly property string sceneHour: sceneCurrent ? Model.sceneHourKey(scene) : ""

  function open() {
    openedFromHotkey = false
    setCenterHoverRevealSuppressed(false)
    root.controller.show()
  }

  function openFromHotkey() {
    openedFromHotkey = true
    root.controller.show()
    Qt.callLater(function() {
      if (root.opened) setCenterHoverRevealSuppressed(true)
    })
  }

  function close() {
    setCenterHoverRevealSuppressed(false)
    root.controller.hide()
  }

  function toggle() {
    if (root.opened) root.close()
    else root.openFromHotkey()
  }

  function switchPanel(direction) {
    if (root.bar && typeof root.bar.switchPanelFrom === "function")
      return root.bar.switchPanelFrom(root.barIdentity, direction)
    return false
  }

  // Third-party plugins are handed PluginBarApi as `bar`, where
  // centerHoverRevealSuppressed is readonly; only the first-party Bar object
  // exposes it as a writable property. Assigning to it threw, which aborted
  // close() before controller.hide() and left the panel's layer surface
  // mapped and grabbing input. Go through the setter both APIs provide.
  function setCenterHoverRevealSuppressed(value) {
    if (root.bar && typeof root.bar.setCenterHoverRevealSuppressed === "function")
      root.bar.setCenterHoverRevealSuppressed(value)
    else if (root.bar && "centerHoverRevealSuppressed" in root.bar)
      root.bar.centerHoverRevealSuppressed = value
  }

  function update(key, value) {
    if (hostWidget && typeof hostWidget.updateSetting === "function") hostWidget.updateSetting(key, value)
  }

  function refresh() {
    if (hostWidget && typeof hostWidget.refresh === "function") hostWidget.refresh()
  }

  // Opens the story behind whichever picture the hero is showing. The link
  // itself is not passed anywhere: `bing-wallpaper open <date>` looks it up and
  // re-checks it against the bing.com allowlist before a browser sees it. The
  // safeLink test here only decides whether there is a story to offer.
  function openStory() {
    if (!Model.safeLink(shown.link)) return
    if (hostWidget && typeof hostWidget.openStory === "function")
      hostWidget.openStory(shown.date ? String(shown.date) : "")
  }

  function applyPreview() {
    if (!previewing || !previewEntry.date) return
    if (hostWidget && typeof hostWidget.applyArchive === "function") hostWidget.applyArchive(previewEntry.date)
  }

  function togglePreview(id) {
    previewId = (previewId === id || id === currentId) ? "" : id
  }

  function openFolder() {
    if (hostWidget && typeof hostWidget.openBackgrounds === "function") hostWidget.openBackgrounds()
  }

  KeyboardPanel {
    id: panel
    anchorItem: root.anchorItem
    owner: root.barIdentity
    bar: root.bar
    open: root.opened
    centerOnBar: true
    focusTarget: keyCatcher
    contentWidth: panel.fittedContentWidth(Style.space(440))
    contentHeight: panel.fittedContentHeight(column.implicitHeight, Style.space(1500))

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: {
        if (root.previewing) root.previewId = ""
        else root.close()
      }
      onReturnRequested: {
        if (root.previewing) root.applyPreview()
        else root.openStory()
      }
      onTabRequested: function(direction) { root.switchPanel(direction) }

      Flickable {
        id: scroll
        anchors.fill: parent
        contentWidth: width
        contentHeight: column.implicitHeight
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: contentHeight > height

        Column {
          id: column
          width: scroll.width
          spacing: Style.space(12)

          // ---- Picture
          Rectangle {
            width: parent.width
            height: Math.round(width * 9 / 16)
            radius: Math.min(Style.space(8), Style.cornerRadius > 0 ? Style.cornerRadius : Style.space(8))
            color: Util.alpha(root.foreground, 0.06)
            clip: true

            Image {
              anchors.fill: parent
              source: root.shown.image ? Util.fileUrl(root.shown.image) : ""
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              sourceSize.width: 960
              smooth: true
              visible: status === Image.Ready && !heroFrame.visible
            }

            // This hour's frame of the living scene, over the original. A
            // frame that is missing or unreadable never becomes Ready, and the
            // original shows through.
            Image {
              id: heroFrame
              anchors.fill: parent
              source: Model.sceneUrl(root.sceneFrame, root.sceneRevision)
              fillMode: Image.PreserveAspectCrop
              asynchronous: true
              sourceSize.width: 960
              smooth: true
              visible: root.sceneFrame !== "" && status === Image.Ready
            }

            Text {
              anchors.centerIn: parent
              visible: !root.shown.image
              text: Model.ICON
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.displayLarge
            }

            // "Preview" ribbon while looking at a picture that is not applied;
            // "Live" while the hero shows this hour's frame.
            Rectangle {
              anchors.top: parent.top
              anchors.left: parent.left
              anchors.margins: Style.space(8)
              visible: root.previewing || heroFrame.visible
              radius: Style.space(4)
              color: Util.alpha("#000000", 0.55)
              implicitWidth: previewLabel.implicitWidth + Style.space(12)
              implicitHeight: previewLabel.implicitHeight + Style.space(6)

              Text {
                id: previewLabel
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.previewing ? "PREVIEW"
                  : ["LIVE", Model.phaseLabel(root.scene.sun ? root.scene.sun.phase : "").toUpperCase()]
                      .filter(function(s) { return s !== "" }).join("  ·  ")
                color: "#ffffff"
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
                font.bold: true
                font.letterSpacing: 1
              }
            }

            // Hover-to-open affordance.
            HoverHandler { id: pictureHover; cursorShape: root.shown.link ? Qt.PointingHandCursor : Qt.ArrowCursor }
            TapHandler { onTapped: root.openStory() }

            Rectangle {
              anchors.fill: parent
              color: Util.alpha(root.foreground, pictureHover.hovered ? 0.06 : 0)
              Behavior on color { ColorAnimation { duration: 120 } }
            }
          }

          // ---- Title, place, credit
          Column {
            width: parent.width
            spacing: Style.space(4)

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.shown.title || "Bing image of the day"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.heading
              font.bold: true
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              visible: root.credit.place !== ""
              textFormat: Text.PlainText
              text: root.credit.place
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              visible: root.credit.credit !== ""
              textFormat: Text.PlainText
              text: root.credit.credit
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: [
                Model.prettyDate(root.shown.date),
                Model.optionLabel(Model.MARKETS, root.shown.market || root.state.market, root.shown.market || root.state.market),
                root.state.mode ? (String(root.state.mode).charAt(0).toUpperCase() + String(root.state.mode).slice(1) + " palette") : ""
              ].filter(function(s) { return s && s !== "" }).join("  ·  ")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.letterSpacing: 0.5
              wrapMode: Text.WordWrap
            }
          }

          // ---- Palette: what the theme looks like for the shown picture
          Column {
            width: parent.width
            spacing: Style.space(6)
            visible: root.swatches.length > 0 || !!root.shown.image

            Row {
              id: swatchRow
              width: parent.width
              spacing: Style.space(4)
              visible: root.swatches.length > 0

              readonly property real chipWidth: root.swatches.length > 0
                ? (width - spacing * (root.swatches.length - 1)) / root.swatches.length : 0

              Repeater {
                model: root.swatches

                Rectangle {
                  required property var modelData
                  width: swatchRow.chipWidth
                  height: Style.space(30)
                  radius: Style.space(4)
                  color: modelData.color
                  border.width: 1
                  border.color: Util.alpha(root.foreground, 0.18)

                  // The background chip carries "Aa" in the foreground colour
                  // so text contrast is visible at a glance.
                  Text {
                    anchors.centerIn: parent
                    visible: parent.modelData.key === "background"
                    text: "Aa"
                    color: root.shown.colors && root.shown.colors.foreground ? root.shown.colors.foreground : root.foreground
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.body
                    font.bold: true
                  }

                  HoverHandler { id: chipHover }
                  PanelToolTip {
                    visible: chipHover.hovered
                    text: parent.modelData.key + "  " + parent.modelData.color
                  }
                }
              }
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.swatches.length > 0
                ? (root.previewing ? "Palette this picture would give the Bing theme" : "Palette of the current Bing theme")
                : (root.state.theme === "aether-missing" ? "Install Aether to preview palettes" : "Palette preview not ready yet")
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // ---- Actions
          Flow {
            width: parent.width
            spacing: Style.space(8)

            Button {
              visible: root.previewing
              iconText: "󰄬"
              text: "Use this picture"
              enabled: !root.busy
              foreground: root.foreground
              accent: root.accent
              selected: true
              fontFamily: root.fontFamily
              bordered: true
              tooltipText: "Set this picture as the wallpaper and rebuild the theme from it"
              onClicked: root.applyPreview()
            }

            Button {
              visible: !root.previewing
              iconText: "󰑐"
              iconSpinning: root.busy
              text: root.busy ? "Refreshing…" : "Refresh"
              enabled: !root.busy
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              tooltipText: "Fetch today's image again and rebuild the theme"
              onClicked: root.refresh()
            }

            Button {
              iconText: "󰖟"
              text: "Open story"
              enabled: !!root.shown.link
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              tooltipText: "Read about this picture on Bing"
              onClicked: root.openStory()
            }

            Button {
              iconText: "󰉏"
              text: "Wallpapers"
              foreground: root.foreground
              fontFamily: root.fontFamily
              bordered: true
              tooltipText: "Open the folder holding this week's images"
              onClicked: root.openFolder()
            }
          }

          PanelSeparator { width: parent.width; foreground: root.foreground }

          // ---- Through the day: the living scene
          PanelSectionHeader {
            text: "THROUGH THE DAY"
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Column {
            width: parent.width
            spacing: Style.space(2)

            // "Night  ·  Mainly clear 45°F  ·  Englewood, Colorado"
            Text {
              width: parent.width
              visible: root.sceneCurrent && text !== ""
              textFormat: Text.PlainText
              text: Model.sceneLine(root.scene, root.units, root.market)
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.WordWrap
            }

            // Open-Meteo's data is CC BY 4.0: the credit goes with the weather.
            Text {
              width: parent.width
              visible: root.sceneCurrent && Model.sceneWeather(root.scene) !== null
              textFormat: Text.PlainText
              text: Model.WEATHER_CREDIT
              color: root.dim
              opacity: 0.8
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            // Why there is no living scene, when there is none.
            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: Model.sceneReasonLine(root.scene, root.sceneOn, root.sceneCurrent)
              color: root.sceneOn && (root.scene.reason === "imagemagick-missing" || root.scene.reason === "no-location")
                ? (root.bar ? root.bar.urgent : Commons.Color.urgent) : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          // Today's frames so far, oldest first, scrolled to the newest.
          ListView {
            id: filmstrip
            width: parent.width
            height: thumbHeight
            visible: count > 0
            orientation: ListView.Horizontal
            spacing: Style.space(6)
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            interactive: contentWidth > width
            model: root.sceneDay

            readonly property real thumbWidth: Math.max(1, Math.floor((width - spacing * 4) / 5))
            readonly property real thumbHeight: Math.round(thumbWidth * 9 / 16)

            function toNewest() { if (count > 0) positionViewAtEnd() }
            onModelChanged: Qt.callLater(toNewest)
            onCountChanged: Qt.callLater(toNewest)
            onWidthChanged: Qt.callLater(toNewest)

            delegate: Item {
              id: frameCard
              required property var modelData
              readonly property var hour: modelData || ({})
              readonly property bool isNow: root.sceneHour !== "" && String(hour.hour || "") === root.sceneHour
              width: filmstrip.thumbWidth
              height: filmstrip.thumbHeight

              Rectangle {
                anchors.fill: parent
                radius: Style.space(6)
                color: Util.alpha(root.foreground, frameHover.hovered ? 0.12 : 0.06)
                border.width: frameCard.isNow ? 2 : 0
                border.color: root.accent
                clip: true
                Behavior on color { ColorAnimation { duration: 120 } }

                Image {
                  anchors.fill: parent
                  anchors.margins: 2
                  source: Model.sceneUrl(frameCard.hour.thumb, Model.hourRevision(frameCard.hour, root.scene))
                  fillMode: Image.PreserveAspectCrop
                  asynchronous: true
                  sourceSize.width: 192
                  smooth: true
                  visible: status === Image.Ready
                }

                // The frame's hour, local time.
                Rectangle {
                  anchors.left: parent.left
                  anchors.bottom: parent.bottom
                  anchors.margins: Style.space(4)
                  visible: hourText.text !== ""
                  radius: Style.space(3)
                  color: Util.alpha("#000000", 0.55)
                  implicitWidth: hourText.implicitWidth + Style.space(8)
                  implicitHeight: hourText.implicitHeight + Style.space(4)

                  Text {
                    id: hourText
                    anchors.centerIn: parent
                    textFormat: Text.PlainText
                    text: Model.hourLabel(frameCard.hour.at)
                    color: "#ffffff"
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                  }
                }

                // A frame painted by an AI model carries a small accent dot.
                Rectangle {
                  anchors.top: parent.top
                  anchors.right: parent.right
                  anchors.margins: Style.space(5)
                  visible: frameCard.hour.engine === "ai"
                  width: Style.space(6)
                  height: width
                  radius: width / 2
                  color: root.accent
                  border.width: 1
                  border.color: Util.alpha("#000000", 0.45)
                }
              }

              HoverHandler { id: frameHover }

              PanelToolTip {
                visible: frameHover.hovered
                text: Model.hourTip(frameCard.hour) + (frameCard.isNow ? "  ·  on screen now" : "")
              }
            }
          }

          Column {
            width: parent.width
            spacing: Style.space(2)
            visible: filmstrip.visible

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "Each hour of today's picture so far; the highlighted one is on screen now."
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Row {
              spacing: Style.space(4)
              visible: root.sceneCurrent && Model.sceneHasAiFrames(root.scene)

              Rectangle {
                anchors.verticalCenter: parent.verticalCenter
                width: Style.space(6)
                height: width
                radius: width / 2
                color: root.accent
              }

              Text {
                textFormat: Text.PlainText
                text: "painted by AI"
                color: root.dim
                font.family: root.fontFamily
                font.pixelSize: Style.font.caption
              }
            }
          }

          // How this hour was made, and what the AI side is up to.
          Column {
            width: parent.width
            spacing: Style.space(2)
            visible: root.sceneCurrent

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: Model.aiLine(root.scene)
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: Model.aiNote(root.scene)
              color: root.dim
              opacity: 0.8
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
              maximumLineCount: 3
              elide: Text.ElideRight
            }
          }

          PanelSeparator { width: parent.width; foreground: root.foreground }

          // ---- This week
          PanelSectionHeader {
            text: "THIS WEEK"
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Text {
            width: parent.width
            textFormat: Text.PlainText
            text: root.entries.length > 0
              ? "Click a picture to preview its palette; the highlighted one is on screen now."
              : (root.busy || root.state.archive === "downloading"
                ? "Fetching this week's pictures…"
                : "This week's pictures appear here after the first fetch.")
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Grid {
            id: archiveGrid
            width: parent.width
            columns: 4
            columnSpacing: Style.space(8)
            rowSpacing: Style.space(8)
            visible: root.entries.length > 0

            readonly property real cardWidth: (width - columnSpacing * (columns - 1)) / columns
            readonly property real swatchHeight: Style.space(6)
            readonly property real cardHeight: Math.round(cardWidth * 9 / 16) + swatchHeight

            Repeater {
              model: root.entries

              Item {
                id: card
                required property var modelData
                readonly property var entry: modelData || ({})
                readonly property bool isCurrent: entry.id === root.currentId
                readonly property bool isPreview: entry.id === root.previewId && !isCurrent
                readonly property var cardSwatches: Model.swatches(entry.colors)
                width: archiveGrid.cardWidth
                height: archiveGrid.cardHeight

                Rectangle {
                  anchors.fill: parent
                  radius: Style.space(6)
                  color: Util.alpha(root.foreground, cardHover.hovered ? 0.12 : 0.06)
                  border.width: card.isCurrent || card.isPreview ? 2 : 0
                  border.color: card.isCurrent ? root.accent : root.foreground
                  clip: true
                  Behavior on color { ColorAnimation { duration: 120 } }

                  Image {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.margins: 2
                    height: parent.height - archiveGrid.swatchHeight - 2
                    source: card.entry.image ? Util.fileUrl(card.entry.image) : ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize.width: 240
                    smooth: true
                    visible: status === Image.Ready
                  }

                  Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: -archiveGrid.swatchHeight / 2
                    visible: !card.entry.image
                    text: "󰇚"
                    color: root.dim
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.icon
                  }

                  // Day label.
                  Rectangle {
                    anchors.top: parent.top
                    anchors.left: parent.left
                    anchors.margins: Style.space(4)
                    radius: Style.space(3)
                    color: Util.alpha("#000000", 0.55)
                    implicitWidth: dayText.implicitWidth + Style.space(8)
                    implicitHeight: dayText.implicitHeight + Style.space(4)

                    Text {
                      id: dayText
                      anchors.centerIn: parent
                      text: Model.dayLabel(card.entry.date)
                      color: "#ffffff"
                      font.family: root.fontFamily
                      font.pixelSize: Style.font.caption
                    }
                  }

                  // The picture's palette, as a thin strip along the bottom.
                  Row {
                    id: strip
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    anchors.margins: 2
                    height: archiveGrid.swatchHeight - 2

                    Repeater {
                      model: card.cardSwatches
                      Rectangle {
                        required property var modelData
                        width: card.cardSwatches.length > 0 ? strip.width / card.cardSwatches.length : 0
                        height: strip.height
                        color: modelData.color
                      }
                    }
                  }
                }

                HoverHandler { id: cardHover; cursorShape: Qt.PointingHandCursor }
                TapHandler { onTapped: root.togglePreview(card.entry.id) }

                PanelToolTip {
                  visible: cardHover.hovered && !!card.entry.title
                  text: (card.entry.title || "") + (card.isCurrent ? "  ·  on screen now" : "")
                }
              }
            }
          }

          PanelSeparator { width: parent.width; foreground: root.foreground }

          // ---- Settings
          PanelSectionHeader {
            text: "SETTINGS"
            foreground: root.foreground
            fontFamily: root.fontFamily
          }

          Toggle {
            width: parent.width
            label: "Re-theme with Aether"
            description: "Rebuild the Bing theme from each day's picture"
            checked: root.applyTheme
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("applyTheme", !root.applyTheme)
          }

          Row {
            width: parent.width
            spacing: Style.space(10)

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "Region"
              value: root.market
              options: Model.MARKETS
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { if (v !== root.market) root.update("market", v) }
            }

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "Palette mode"
              value: root.mode
              options: Model.MODES
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { if (v !== root.mode) root.update("mode", v) }
            }
          }

          Dropdown {
            width: parent.width
            label: "Palette style"
            value: root.extractMode
            options: Model.EXTRACT_MODES
            enabled: root.applyTheme
            opacity: root.applyTheme ? 1 : 0.5
            foreground: root.foreground
            fontFamily: root.fontFamily
            onChanged: function(v) { if (v !== root.extractMode) root.update("extractMode", v) }
          }

          Toggle {
            width: parent.width
            label: "Living scene"
            description: root.sceneOn && root.scene.reason === "imagemagick-missing"
              ? "Needs ImageMagick — run: bing-wallpaper install-deps"
              : "Relight today's picture every hour for the time of day and the weather. Off keeps it as Bing took it"
            checked: root.sceneOn
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("scene", !root.sceneOn)
          }

          // How much AI the scene may use a day. The value is written as a
          // number straight into shell.json (not through `set`), so the
          // options only ever hold valid ones.
          Row {
            width: parent.width
            spacing: Style.space(10)

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "AI paintings a day"
              value: String(root.aiDailyLimit)
              options: Model.aiLimitOptions(root.sceneCurrent ? root.scene.ai : ({}), root.aiDailyLimit)
              enabled: root.sceneOn
              opacity: root.sceneOn ? 1 : 0.5
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { var n = Number(v); if (n !== root.aiDailyLimit) root.update("aiDailyLimit", n) }
            }

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "AI provider"
              value: root.aiProvider
              options: Model.AI_PROVIDERS
              enabled: root.aiOn
              opacity: root.aiOn ? 1 : 0.5
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { if (v !== root.aiProvider) root.update("aiProvider", v) }
            }
          }

          Text {
            width: parent.width
            visible: root.sceneOn && text !== ""
            textFormat: Text.PlainText
            text: Model.aiBudgetLine(root.sceneCurrent ? root.scene.ai : ({}), root.aiDailyLimit)
            color: root.dim
            font.family: root.fontFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
          }

          Toggle {
            width: parent.width
            label: "AI critic"
            description: root.claudeKey
              ? "Claude checks each painting against the original and may ask for one more try, which counts as a painting"
              : "Claude checks each painting; needs a key: bing-wallpaper ai-key anthropic"
            checked: root.aiCritic
            enabled: root.aiApplies
            opacity: root.aiApplies ? 1 : 0.5
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("aiCritic", !root.aiCritic)
          }

          Row {
            width: parent.width
            spacing: Style.space(10)

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "Clock and weather"
              value: root.sceneClock
              options: Model.SCENE_CLOCKS
              enabled: root.sceneOn
              opacity: root.sceneOn ? 1 : 0.5
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { if (v !== root.sceneClock) root.update("sceneClock", v) }
            }

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "Units"
              value: root.units
              options: Model.UNITS
              enabled: root.sceneOn
              opacity: root.sceneOn ? 1 : 0.5
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { if (v !== root.units) root.update("units", v) }
            }
          }

          // sceneLocation is free text, so it is only ever set from the
          // terminal; the panel shows it read-only.
          Column {
            width: parent.width
            spacing: Style.space(2)
            opacity: root.sceneOn && root.sceneClock === "here" ? 1 : 0.5

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "Your location"
              color: root.foreground
              font.family: root.fontFamily
              font.pixelSize: Style.font.body
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: Model.locationLine(root.sceneLocation, root.sceneCurrent ? root.scene : ({}), root.sceneClock)
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: Model.LOCATION_HINT
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }

          Toggle {
            width: parent.width
            label: "Weather layer"
            description: "Rain, snow, fog, lightning and stars over the wallpaper on every screen"
            checked: root.sceneLayer
            enabled: root.sceneOn
            opacity: root.sceneOn ? 1 : 0.5
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("sceneLayer", !root.sceneLayer)
          }

          Toggle {
            width: parent.width
            label: "Motion"
            description: "Drift slowly and crossfade between the hours; off leaves just the weather over the wallpaper"
            checked: root.sceneMotion
            enabled: root.sceneOn && root.sceneLayer
            opacity: root.sceneOn && root.sceneLayer ? 1 : 0.5
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("sceneMotion", !root.sceneMotion)
          }

          Toggle {
            width: parent.width
            label: "Scene caption"
            description: "A quiet line in the corner: the place, the hour and the weather"
            checked: root.sceneCaption
            enabled: root.sceneOn && root.sceneLayer
            opacity: root.sceneOn && root.sceneLayer ? 1 : 0.5
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("sceneCaption", !root.sceneCaption)
          }

          Toggle {
            width: parent.width
            label: "Use as screensaver"
            description: root.state.screensaver === "magick-missing"
              ? "Needs ImageMagick — run: bing-wallpaper install-deps"
              : "Draw today's picture as the Omarchy screensaver art"
            checked: root.screensaver
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("screensaver", !root.screensaver)
          }

          Row {
            width: parent.width
            spacing: Style.space(10)

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "Screensaver style"
              value: root.screensaverStyle
              options: Model.SCREENSAVER_STYLES
              enabled: root.screensaver
              opacity: root.screensaver ? 1 : 0.5
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { if (v !== root.screensaverStyle) root.update("screensaverStyle", v) }
            }

            Dropdown {
              width: (parent.width - parent.spacing) / 2
              label: "Screensaver size"
              value: root.screensaverSize
              options: Model.SCREENSAVER_SIZES
              enabled: root.screensaver
              opacity: root.screensaver ? 1 : 0.5
              foreground: root.foreground
              fontFamily: root.fontFamily
              onChanged: function(v) { if (v !== root.screensaverSize) root.update("screensaverSize", v) }
            }
          }

          Toggle {
            width: parent.width
            label: "Caption"
            description: "Name the picture and its place under the art"
            checked: root.screensaverCaption
            enabled: root.screensaver
            opacity: root.screensaver ? 1 : 0.5
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("screensaverCaption", !root.screensaverCaption)
          }

          Toggle {
            width: parent.width
            label: "Parallax drift"
            description: "Shift the scene by depth between effects, so the camera seems to move"
            checked: root.screensaverParallax
            enabled: root.screensaver && root.parallaxApplies
            opacity: root.screensaver && root.parallaxApplies ? 1 : 0.5
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("screensaverParallax", !root.screensaverParallax)
          }

          Toggle {
            width: parent.width
            label: "Show on lock screen"
            description: root.state.lockScreen === "no-explorer"
              ? "Needs the Lock Screen Explorer plugin; the stock lock shows the picture blurred"
              : "Today's picture sharp behind the lock, with its title and place"
            checked: root.lockScreen
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("lockScreen", !root.lockScreen)
          }

          Toggle {
            width: parent.width
            label: "Tell me about updates"
            description: "Check GitHub once a day for a new release of this plugin; it never updates itself"
            checked: root.updateCheck
            foreground: root.foreground
            fontFamily: root.fontFamily
            onClicked: root.update("updateCheck", !root.updateCheck)
          }

          // ---- Status
          Column {
            width: parent.width
            spacing: Style.space(2)

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: root.updateCheck ? Model.updateLine(root.state) : ""
              color: root.accent
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              font.weight: Font.DemiBold
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: root.busy && root.state.archive !== "downloading" ? "Fetching today's image…" : Model.statusLine(root.state)
              color: root.state.status === "error" ? (root.bar ? root.bar.urgent : Commons.Color.urgent) : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: Model.archiveLine(root.state, root.archive)
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: Model.screensaverLine(root.state)
              color: root.state.screensaver === "magick-missing" || root.state.screensaver === "failed"
                ? (root.bar ? root.bar.urgent : Commons.Color.urgent) : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: Model.lockScreenLine(root.state)
              color: root.state.lockScreen === "failed" ? (root.bar ? root.bar.urgent : Commons.Color.urgent) : root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }

            Text {
              width: parent.width
              visible: text !== ""
              textFormat: Text.PlainText
              text: Model.nextCheckText(root.state)
              color: root.dim
              font.family: root.fontFamily
              font.pixelSize: Style.font.caption
              wrapMode: Text.WordWrap
            }
          }
        }
      }
    }
  }
}
