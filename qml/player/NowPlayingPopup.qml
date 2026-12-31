pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Window
import Swift

// the song popup: when the song changes, or a media key is pressed, while
// swift is not the active window, a small player shows in the screen's top
// right corner, over every other window, on the immersive player's backdrop.
// it rolls in over the screen's edge as a circle holding the cover and
// springs open into a pill; after a few seconds, but not while the pointer is
// on it, the cover pulls it shut and carries it off the same way.
Window {
    id: popup

    /// the main window: the popup shows only while it is not the active one
    required property Window owner

    readonly property MaterialScheme scheme: PlayerStyle.darkScheme
    // the restored song at startup is no change worth showing
    property bool armed: false
    // room left of the card for the spring to overshoot into
    readonly property real pad: 24
    readonly property real cardWidth: 430
    // the card's gap to the screen's right edge. the window itself reaches the
    // edge, so the shape slides off the screen rather than into a line short
    // of it; only the card takes the pointer (App.pinOverlay)
    readonly property real inset: 22
    // where the shape's right edge rests, and where its left edge hides
    readonly property real restRight: width - inset
    readonly property real hiddenLeft: width + 2

    /// the shape's edges, in window points, as the motions below move them
    property real shapeLeft: hiddenLeft
    property real shapeRight: hiddenLeft + height

    width: pad + cardWidth + inset
    height: 124
    color: "transparent"
    visible: false
    // not the main window's child: a transient popup would follow it around
    transientParent: null
    title: qsTr("Now Playing")

    Component.onCompleted: App.pinOverlay(popup, 58, Qt.rect(pad, 0, cardWidth, height))

    function present() {
        if (!Settings.songPopup || !Player.hasSong || owner.active) {
            return
        }
        hiding.stop()
        visible = true
        if ((shapeLeft !== pad || shapeRight !== restRight) && !showing.running) {
            showing.restart()
        }
        stay.restart()
    }

    function dismiss() {
        if (!visible || hiding.running) {
            return
        }
        showing.stop()
        hiding.restart()
    }

    Timer {
        interval: 3000
        running: true
        onTriggered: popup.armed = true
    }

    Connections {
        target: Player
        function onCurrentSongChanged() {
            if (popup.armed) {
                popup.present()
            }
        }
        function onExternallyControlled() {
            popup.present()
        }
    }

    Connections {
        target: popup.owner
        function onActiveChanged() {
            if (popup.owner.active) {
                popup.dismiss()
            }
        }
    }

    Connections {
        target: Settings
        function onSongPopupChanged() {
            if (!Settings.songPopup) {
                popup.dismiss()
            }
        }
    }

    Timer {
        id: stay
        interval: 5000
        onTriggered: if (hover.hovered) restart(); else popup.dismiss()
    }

    // where a motion picks the edges up, so one can take over from the other
    property real leftFrom: 0
    property real rightFrom: 0

    // in: the circle rolls in over the edge and springs open into the pill.
    // each edge rides one damped spring, the cover's (left) a looser one, so
    // the cover speeds up once and settles once: two staged motions slowed
    // it between them, and a bezier overshoot crept back, both read as a hitch
    property real clock: 0

    function spring(t: real, damping: real, omega: real): real {
        if (t <= 0) {
            return 0
        }
        const decay = damping * omega
        const wd = omega * Math.sqrt(1 - damping * damping)
        return 1 - Math.exp(-decay * t) * (Math.cos(wd * t) + decay / wd * Math.sin(wd * t))
    }

    onClockChanged: {
        if (!showing.running) {
            return
        }
        shapeRight = rightFrom + (restRight - rightFrom) * spring(clock, 0.9, 20)
        shapeLeft = Math.min(leftFrom + (pad - leftFrom) * spring(clock, 0.72, 13), shapeRight - height)
    }

    SequentialAnimation {
        id: showing
        ScriptAction {
            script: {
                popup.leftFrom = popup.shapeLeft
                popup.rightFrom = popup.shapeRight
            }
        }
        NumberAnimation {
            target: popup
            property: "clock"
            from: 0
            // seconds of spring time, both springs settle within it
            to: 0.9
            duration: Appearance.motion(900)
        }
        ScriptAction {
            script: {
                popup.shapeLeft = popup.pad
                popup.shapeRight = popup.restRight
            }
        }
    }

    // out: the cover pulls the pill shut and carries the circle off over the
    // edge, one motion that only speeds up. the right edge gives way softly
    // once the cover comes within a circle of it. shutting first and rolling
    // out after stopped the cover dead between the two: the hitch on leaving
    property real leaving: 0

    onLeavingChanged: {
        if (!hiding.running) {
            return
        }
        shapeLeft = leftFrom + (hiddenLeft - leftFrom) * leaving
        // softplus: nothing while the cover is far, the cover plus a circle once near
        const give = 16 * Math.log(1 + Math.exp((shapeLeft + height - restRight) / 16))
        shapeRight = Math.max(rightFrom, restRight + give)
    }

    SequentialAnimation {
        id: hiding
        ScriptAction {
            script: {
                popup.leftFrom = popup.shapeLeft
                popup.rightFrom = popup.shapeRight
            }
        }
        NumberAnimation {
            target: popup
            property: "leaving"
            from: 0
            to: 1
            duration: Appearance.motion(420)
            easing.type: Easing.BezierSpline
            easing.bezierCurve: Appearance.curves.emphasizedAccel
        }
        // the empty frame reaches the screen before the window goes
        PauseAnimation {
            duration: Appearance.motion(40)
        }
        ScriptAction {
            script: {
                popup.visible = false
                popup.shapeLeft = popup.hiddenLeft
                popup.shapeRight = popup.hiddenLeft + popup.height
            }
        }
    }

    Item {
        id: stage
        anchors.fill: parent

        HoverHandler {
            id: hover
        }

        // the shape and its entrance are one pass over the whole window
        layer.enabled: true
        layer.smooth: true
        layer.effect: ShaderEffect {
            property size itemSize: Qt.size(stage.width, stage.height)
            property real shapeLeft: popup.shapeLeft
            property real shapeRight: popup.shapeRight
            property real cardLeft: popup.pad
            property real cardWidth: popup.cardWidth
            property real rightRadius: 26
            fragmentShader: "qrc:/shaders/now_playing_popup.frag.qsb"
        }

        Item {
            id: card
            x: popup.pad
            width: popup.cardWidth
            height: parent.height

            LiquidBackdrop {
                anchors.fill: parent
                shown: popup.visible
            }

            // a little shade, so white text holds on the brightest covers
            Rectangle {
                anchors.fill: parent
                color: Qt.rgba(0, 0, 0, 0.18)
            }

            ArtworkImage {
                id: cover
                anchors.left: parent.left
                anchors.leftMargin: 26
                anchors.verticalCenter: parent.verticalCenter
                width: 84
                height: 84
                radius: Appearance.sizes.smallArtworkRadius
                source: Player.currentSong.artworkUrl
                crossfade: true
            }

            Column {
                anchors.left: cover.right
                anchors.leftMargin: 16
                anchors.right: parent.right
                anchors.rightMargin: 22
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                TitleText {
                    width: parent.width
                    text: Player.currentSong.name
                    elide: Text.ElideRight
                    animateChange: true
                    changeDistanceX: 6
                    changeDistanceY: 0
                    font.pixelSize: Appearance.fontSize.small
                    color: "white"
                }
                StyledText {
                    width: parent.width
                    text: Format.joined([Player.currentSong.artists, Player.currentSong.albumName], " · ")
                    elide: Text.ElideRight
                    font.pixelSize: Appearance.fontSize.smaller
                    color: Qt.rgba(1, 1, 1, 0.65)
                }

                SeekBar {
                    id: seek
                    width: parent.width
                    height: 18
                    scheme: popup.scheme
                    followsCrossfade: true
                    activeColor: "white"
                    trackColor: Qt.rgba(1, 1, 1, 0.22)
                }

                Item {
                    width: parent.width
                    height: 36

                    Time {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: Format.playbackTime(seek.displayPositionMs)
                    }

                    Row {
                        anchors.centerIn: parent
                        spacing: 4

                        TransportButton {
                            anchors.verticalCenter: parent.verticalCenter
                            scheme: popup.scheme
                            effect: TransportButton.NudgeLeft
                            symbol: "skip_previous"
                            hoverShape: "arrow"
                            hoverAngle: -90
                            size: 28
                            iconSize: 20
                            fillWhenToggled: false
                            enabled: Player.canSkipBackward
                            onClicked: Player.skipBackward()
                            alwaysFilled: true
                        }
                        PlayButton {
                            anchors.verticalCenter: parent.verticalCenter
                            implicitWidth: 34
                            implicitHeight: 34
                            enabled: Player.hasSong
                            color: "white"
                            hoverColor: Qt.rgba(1, 1, 1, 0.85)
                            iconColor: "black"
                            onClicked: Player.togglePlayback()
                        }
                        TransportButton {
                            anchors.verticalCenter: parent.verticalCenter
                            scheme: popup.scheme
                            effect: TransportButton.NudgeRight
                            symbol: "skip_next"
                            hoverShape: "arrow"
                            hoverAngle: 90
                            size: 28
                            iconSize: 20
                            enabled: Player.canSkipForward
                            onClicked: Player.skipForward()
                            alwaysFilled: true
                        }
                    }

                    Time {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "−" + Format.playbackTime(Math.max(seek.durationMs - seek.displayPositionMs, 0))
                    }
                }
            }
        }
    }

    component Time: StyledText {
        tabularNumbers: true
        font.pixelSize: Appearance.fontSize.smallest + 1
        font.weight: Font.Medium
        color: Qt.rgba(1, 1, 1, 0.8)
    }
}
