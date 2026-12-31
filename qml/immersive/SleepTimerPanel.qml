pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls.Basic
import Swift

// the sleep timer (SleepTimerPanel): hours and minutes to pick, then a
// countdown in their place while it runs, how the music fades, and the button
// that starts or cancels it. seconds are offered only with debugging on.
// its second mode does the opposite: a playlist starts at a time of day.
Item {
    id: root

    property MaterialScheme scheme: PlayerStyle.darkScheme
    readonly property color secondaryText: Qt.rgba(1, 1, 1, 0.6)
    readonly property list<string> fades: ["none", "finalSeconds", "entire"]
    readonly property list<string> explanations: [
        qsTr("track just stops when the timer runs out"),
        qsTr("track fades out at the last 10 seconds"),
        qsTr("track steadily fades out along with the timers whole duration, volume cant be adjusted during this time...")
    ]
    readonly property int fadeIndex: Math.max(0, fades.indexOf(Settings.sleepTimerFade))

    property int hours: 0
    property int minutes: 30
    property int seconds: 0
    readonly property int duration: hours * 3600 + minutes * 60 + (Settings.debuggingEnabled ? seconds : 0)

    // the countdown, refreshed each second it is on screen
    property int remaining: 0
    property int startRemaining: 0

    // 0: the sleep timer, 1: a playlist starting at a time of day. opens on
    // whichever is running
    property int mode: Player.startScheduled && !Player.sleepTimerRunning ? 1 : 0

    // the next full hour, to start from
    property int startHour: (new Date().getHours() + 1) % 24
    property int startMinute: 0
    property int startSecond: 0
    property int startMillisecond: 0
    // the playlist open beneath, if any, to start from
    property playlist chosen: Library.selectedPlaylist
    // the clock, kept current while the time is being picked, for today or tomorrow
    property double now: Date.now()
    readonly property bool startIsTomorrow: {
        const today = new Date(now)
        const at = ((startHour * 60 + startMinute) * 60 + startSecond) * 1000 + startMillisecond
        return at <= ((today.getHours() * 60 + today.getMinutes()) * 60 + today.getSeconds()) * 1000 + today.getMilliseconds()
    }

    function refresh() {
        const deadline = Player.sleepTimerDeadline
        remaining = Player.sleepTimerRunning ? Math.max(0, Math.ceil((deadline.getTime() - Date.now()) / 1000)) : 0
        startRemaining = Player.startScheduled ? Math.max(0, Math.ceil((Player.scheduledStartAt.getTime() - Date.now()) / 1000)) : 0
    }

    // 23:59:44, or 23:59:44.500 once there are milliseconds
    function clock(hour: int, minute: int, second: int, millisecond: int): string {
        const text = String(hour).padStart(2, "0") + ":" + String(minute).padStart(2, "0") + ":" + String(second).padStart(2, "0")
        return millisecond > 0 ? text + "." + String(millisecond).padStart(3, "0") : text
    }

    function positional(total: int): string {
        const h = Math.floor(total / 3600)
        const m = Math.floor(total % 3600 / 60)
        const s = total % 60
        return h + ":" + String(m).padStart(2, "0") + ":" + String(s).padStart(2, "0")
    }

    implicitHeight: column.implicitHeight + 44

    Timer {
        interval: 1000
        repeat: true
        running: (Player.sleepTimerRunning || Player.startScheduled) && root.visible
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
    Timer {
        interval: 250
        repeat: true
        running: root.visible && root.mode === 1 && !Player.startScheduled
        onTriggered: root.now = Date.now()
    }
    Connections {
        target: Player
        function onSleepTimerChanged() { root.refresh() }
        function onScheduledStartChanged() { root.refresh() }
    }

    // a playlist to pick in start mode
    component PlaylistChoice: Rectangle {
        id: choice

        required property var playlist
        required property string playlistId
        required property string name
        required property int songCount
        readonly property bool chosen: root.chosen.id === playlistId

        width: parent?.width ?? 0
        height: 40
        radius: 12
        color: chosen ? Qt.rgba(1, 1, 1, 0.18) : (choiceMouse.containsMouse ? Qt.rgba(1, 1, 1, 0.08) : "transparent")

        StyledText {
            anchors.left: parent.left
            anchors.right: count.left
            anchors.leftMargin: 14
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            text: choice.name
            elide: Text.ElideRight
            font.weight: choice.chosen ? Font.Medium : Font.Normal
            color: "white"
        }
        StyledText {
            id: count
            anchors.right: parent.right
            anchors.rightMargin: 14
            anchors.verticalCenter: parent.verticalCenter
            text: Format.songCount(choice.songCount)
            font.pixelSize: Appearance.fontSize.smaller
            color: root.secondaryText
        }
        MouseArea {
            id: choiceMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.chosen = choice.playlist
        }
    }

    component Stepper: Rectangle {
        id: stepper

        property int value
        property int maximum
        property int step: 1
        property string unit
        signal stepped(int value)

        implicitWidth: row.implicitWidth + 8
        implicitHeight: 44
        radius: height / 2
        color: Qt.rgba(1, 1, 1, 0.08)

        Row {
            id: row
            anchors.centerIn: parent
            spacing: 2

            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                scheme: root.scheme
                symbol: "remove"
                size: 36
                iconSize: 20
                iconColor: "white"
                colBackgroundHover: Qt.rgba(1, 1, 1, 0.1)
                enabled: stepper.value > 0
                autoRepeat: true
                onClicked: stepper.stepped(Math.max(0, stepper.value - stepper.step))
            }
            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                width: 64
                horizontalAlignment: Text.AlignHCenter
                text: stepper.value + " " + stepper.unit
                tabularNumbers: true
                font.weight: Font.Medium
                color: "white"
            }
            IconButton {
                anchors.verticalCenter: parent.verticalCenter
                scheme: root.scheme
                symbol: "add"
                size: 36
                iconSize: 20
                iconColor: "white"
                colBackgroundHover: Qt.rgba(1, 1, 1, 0.1)
                enabled: stepper.value < stepper.maximum
                autoRepeat: true
                onClicked: stepper.stepped(Math.min(stepper.maximum, stepper.value + stepper.step))
            }
        }

        WheelHandler {
            onWheel: (event) => {
                const step = event.angleDelta.y > 0 ? stepper.step : (event.angleDelta.y < 0 ? -stepper.step : 0)
                const next = Math.min(stepper.maximum, Math.max(0, stepper.value + step))
                if (next !== stepper.value) {
                    stepper.stepped(next)
                }
            }
        }
    }

    Column {
        id: column
        y: 44
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.min(parent.width, 380)
        spacing: 18

        SegmentedControl {
            width: parent.width
            segmentWidth: (width - 2 * inset) / 2
            scheme: root.scheme
            trackColor: Qt.rgba(1, 1, 1, 0.08)
            indicatorColor: Qt.rgba(1, 1, 1, 0.92)
            contentColor: Qt.rgba(1, 1, 1, 0.8)
            selectedContentColor: "#141414"
            currentIndex: root.mode
            segments: [
                Segment { text: qsTr("Sleep"); symbol: "bedtime" },
                Segment { text: qsTr("Start Playlist"); symbol: "alarm" }
            ]
            onActivated: (index) => root.mode = index
        }

        Column {
            width: parent.width
            spacing: 18
            visible: root.mode === 0

        // the picker and the countdown share a place and cross-fade; the
        // place grows with a spring to hold the countdown's ring
        Item {
            width: parent.width
            height: Player.sleepTimerRunning ? countdown.implicitHeight : pickers.implicitHeight

            Behavior on height {
                ElementMove {}
            }

            Row {
                id: pickers
                anchors.centerIn: parent
                spacing: 12
                opacity: Player.sleepTimerRunning ? 0 : 1
                visible: opacity > 0

                Behavior on opacity {
                    NumberAnimation { duration: Appearance.duration(240); easing.type: Easing.InOutQuad }
                }

                Stepper {
                    value: root.hours
                    maximum: 12
                    unit: "h"
                    onStepped: (value) => root.hours = value
                }
                Stepper {
                    value: root.minutes
                    maximum: 59
                    unit: "min"
                    onStepped: (value) => root.minutes = value
                }
                Stepper {
                    visible: Settings.debuggingEnabled
                    value: root.seconds
                    maximum: 59
                    unit: "s"
                    onStepped: (value) => root.seconds = value
                }
            }

            // what is left, in figures and as a wavy ring that drains
            Item {
                id: countdown
                anchors.centerIn: parent
                implicitWidth: 236
                implicitHeight: 236
                width: implicitWidth
                height: implicitHeight
                opacity: Player.sleepTimerRunning ? 1 : 0
                visible: opacity > 0

                Behavior on opacity {
                    NumberAnimation { duration: Appearance.duration(240); easing.type: Easing.InOutQuad }
                }

                SquiggleRing {
                    anchors.fill: parent
                    color: root.scheme.primary
                    trackColor: Qt.rgba(1, 1, 1, 0.14)
                    thickness: 5
                    amplitude: 3
                    wavelength: 24
                    progress: Player.sleepTimerDuration > 0 ? Math.min(1, root.remaining / Player.sleepTimerDuration) : 0

                    // the seconds tick; the ring glides between them
                    Behavior on progress {
                        NumberAnimation { duration: 1000 }
                    }
                }

                Column {
                    anchors.centerIn: parent
                    spacing: 6

                    RollingText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: root.positional(root.remaining)
                        pixelSize: 40
                        weight: Font.Bold
                        rounded: true
                        color: "white"
                    }
                    StyledText {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: qsTr("until playback stops")
                        color: root.secondaryText
                    }
                }
            }
        }

        SegmentedControl {
            id: fadePicker
            width: parent.width
            segmentWidth: (width - 2 * inset) / 3
            scheme: root.scheme
            trackColor: Qt.rgba(1, 1, 1, 0.08)
            indicatorColor: Qt.rgba(1, 1, 1, 0.92)
            contentColor: Qt.rgba(1, 1, 1, 0.8)
            selectedContentColor: "#141414"
            currentIndex: root.fadeIndex
            enabled: !Player.sleepTimerRunning
            opacity: enabled ? 1 : 0.38
            segments: [
                Segment { text: qsTr("None") },
                Segment { text: qsTr("Last 10 Seconds") },
                Segment { text: qsTr("Whole Timer") }
            ]
            onActivated: (index) => Settings.sleepTimerFade = root.fades[index]
        }

        Column {
            width: parent.width
            spacing: 8

            TextButton {
                anchors.horizontalCenter: parent.horizontalCenter
                scheme: root.scheme
                symbol: Player.sleepTimerRunning ? "close" : "bedtime"
                text: Player.sleepTimerRunning ? qsTr("Cancel Timer") : qsTr("Start Timer")
                colBackground: Qt.rgba(1, 1, 1, 0.14)
                colBackgroundHover: Qt.rgba(1, 1, 1, 0.2)
                colRipple: Qt.rgba(1, 1, 1, 0.24)
                labelColor: Player.sleepTimerRunning ? root.scheme.error : "white"
                enabled: Player.sleepTimerRunning || root.duration > 0
                onClicked: {
                    if (Player.sleepTimerRunning) {
                        Player.cancelSleepTimer()
                    } else {
                        Player.startSleepTimer(root.duration, Settings.sleepTimerFade)
                    }
                }
            }

            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: root.explanations[root.fadeIndex]
                wrapMode: Text.Wrap
                font.pixelSize: Appearance.fontSize.smaller
                color: root.secondaryText
                animateChange: true
                changeDistanceY: 0
            }
        }
        }

        // start mode: a time of day and a playlist, then a countdown to it
        Column {
            width: parent.width
            spacing: 18
            visible: root.mode === 1

            Item {
                width: parent.width
                height: Player.startScheduled ? startCountdown.implicitHeight : startPickers.implicitHeight

                Behavior on height {
                    ElementMove {}
                }

                Grid {
                    id: startPickers
                    anchors.centerIn: parent
                    columns: 2
                    spacing: 12
                    opacity: Player.startScheduled ? 0 : 1
                    visible: opacity > 0

                    Behavior on opacity {
                        NumberAnimation { duration: Appearance.duration(240); easing.type: Easing.InOutQuad }
                    }

                    Stepper {
                        value: root.startHour
                        maximum: 23
                        unit: "h"
                        onStepped: (value) => root.startHour = value
                    }
                    Stepper {
                        value: root.startMinute
                        maximum: 59
                        unit: "min"
                        onStepped: (value) => root.startMinute = value
                    }
                    Stepper {
                        value: root.startSecond
                        maximum: 59
                        unit: "s"
                        onStepped: (value) => root.startSecond = value
                    }
                    Stepper {
                        value: root.startMillisecond
                        maximum: 990
                        step: 10
                        unit: "ms"
                        onStepped: (value) => root.startMillisecond = value
                    }
                }

                Item {
                    id: startCountdown
                    anchors.centerIn: parent
                    implicitWidth: 236
                    implicitHeight: 236
                    width: implicitWidth
                    height: implicitHeight
                    opacity: Player.startScheduled ? 1 : 0
                    visible: opacity > 0

                    Behavior on opacity {
                        NumberAnimation { duration: Appearance.duration(240); easing.type: Easing.InOutQuad }
                    }

                    SquiggleRing {
                        anchors.fill: parent
                        color: root.scheme.primary
                        trackColor: Qt.rgba(1, 1, 1, 0.14)
                        thickness: 5
                        amplitude: 3
                        wavelength: 24
                        progress: Player.scheduledStartDuration > 0 ? Math.min(1, root.startRemaining / Player.scheduledStartDuration) : 0

                        Behavior on progress {
                            NumberAnimation { duration: 1000 }
                        }
                    }

                    Column {
                        anchors.centerIn: parent
                        width: parent.width - 48
                        spacing: 6

                        RollingText {
                            anchors.horizontalCenter: parent.horizontalCenter
                            text: root.positional(root.startRemaining)
                            pixelSize: 40
                            weight: Font.Bold
                            rounded: true
                            color: "white"
                        }
                        StyledText {
                            width: parent.width
                            horizontalAlignment: Text.AlignHCenter
                            text: qsTr("until “%1” starts").arg(Player.scheduledStartName)
                            elide: Text.ElideMiddle
                            color: root.secondaryText
                        }
                    }
                }
            }

            StyledText {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: {
                    if (Player.startScheduled) {
                        const at = Player.scheduledStartAt
                        return qsTr("Starts at %1").arg(root.clock(at.getHours(), at.getMinutes(), at.getSeconds(), at.getMilliseconds()))
                    }
                    const at = root.clock(root.startHour, root.startMinute, root.startSecond, root.startMillisecond)
                    return root.startIsTomorrow ? qsTr("Starts tomorrow at %1").arg(at) : qsTr("Starts today at %1").arg(at)
                }
                color: root.secondaryText
            }

            // every playlist, the person's own files' ones after spotify's
            Flickable {
                width: parent.width
                height: 180
                visible: !Player.startScheduled
                clip: true
                contentHeight: choices.implicitHeight
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: StyledScrollBar {}

                Column {
                    id: choices
                    width: parent.width
                    spacing: 2

                    Repeater {
                        model: Library.playlists
                        delegate: PlaylistChoice {}
                    }
                    Repeater {
                        model: LocalFiles.playlists
                        delegate: PlaylistChoice {}
                    }
                }
            }

            Column {
                width: parent.width
                spacing: 8

                TextButton {
                    anchors.horizontalCenter: parent.horizontalCenter
                    scheme: root.scheme
                    symbol: Player.startScheduled ? "close" : "alarm"
                    text: Player.startScheduled ? qsTr("Cancel Start") : qsTr("Schedule Start")
                    colBackground: Qt.rgba(1, 1, 1, 0.14)
                    colBackgroundHover: Qt.rgba(1, 1, 1, 0.2)
                    colRipple: Qt.rgba(1, 1, 1, 0.24)
                    labelColor: Player.startScheduled ? root.scheme.error : "white"
                    enabled: Player.startScheduled || root.chosen.valid
                    onClicked: {
                        if (Player.startScheduled) {
                            Player.cancelScheduledStart()
                        } else {
                            Player.scheduleStart(root.startHour, root.startMinute, root.startSecond, root.startMillisecond,
                                                 root.chosen)
                        }
                    }
                }

                StyledText {
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: Player.startScheduled ? qsTr("Swift has to stay open and the computer awake")
                                                : root.chosen.valid ? qsTr("plays “%1” from the top").arg(root.chosen.name)
                                                                          : qsTr("pick a playlist to start")
                    wrapMode: Text.Wrap
                    font.pixelSize: Appearance.fontSize.smaller
                    color: root.secondaryText
                }
            }
        }
    }
}
