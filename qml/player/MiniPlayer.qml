pragma ComponentBehavior: Bound
import QtQuick
import Swift

// the whole window as a small player, once it is made too small for the
// library: the cover, the song, its seek line, the transport, the volume and
// the star. dragging it anywhere moves the window.
Rectangle {
    id: root

    property MaterialScheme scheme: Settings.playerBarCoverColors ? PlayerStyle.scheme : Appearance.colors
    readonly property bool saved: Library.savedRevision >= 0 && Player.hasSong && Library.isSaved(Player.currentSong.uri)

    color: scheme.surfaceContainer

    Behavior on color {
        ElementMoveFastColor {}
    }

    DragHandler {
        target: null
        onActiveChanged: if (active) root.Window.window.startSystemMove()
    }

    ArtworkImage {
        id: cover
        anchors.left: parent.left
        anchors.leftMargin: 10
        anchors.verticalCenter: parent.verticalCenter
        width: Math.max(0, Math.min(parent.height - 20, parent.width * 0.38))
        height: width
        radius: Appearance.sizes.smallArtworkRadius
        source: Player.currentSong.artworkUrl
        crossfade: true

    }

    Column {
        anchors.left: cover.right
        anchors.leftMargin: 12
        anchors.right: parent.right
        anchors.rightMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        spacing: 4

        TitleText {
            width: parent.width
            text: Player.hasSong ? Player.currentSong.name : qsTr("Not Playing")
            elide: Text.ElideRight
            animateChange: true
            changeDistanceX: 6
            changeDistanceY: 0
            font.pixelSize: Appearance.fontSize.small
            color: root.scheme.onSurface
        }
        StyledText {
            width: parent.width
            text: Player.hasSong ? Player.currentSong.artists : qsTr("Choose something to play")
            elide: Text.ElideRight
            font.pixelSize: Appearance.fontSize.smaller
            color: root.scheme.onSurfaceVariant
        }

        SeekBar {
            width: parent.width
            height: 18
            scheme: root.scheme
        }

        Item {
            width: parent.width
            height: 40

            Row {
                anchors.left: parent.left
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                TransportButton {
                    anchors.verticalCenter: parent.verticalCenter
                    scheme: root.scheme
                    effect: TransportButton.NudgeLeft
                    symbol: "skip_previous"
                    hoverShape: "arrow"
                    hoverAngle: -90
                    size: 28
                    iconSize: 20
                    fillWhenToggled: false
                    enabled: Player.canSkipBackward
                    tooltip: qsTr("Previous song")
                    onClicked: Player.skipBackward()
                    alwaysFilled: true
                }
                PlayButton {
                    anchors.verticalCenter: parent.verticalCenter
                    implicitWidth: 36
                    implicitHeight: 36
                    enabled: Player.hasSong
                    color: root.scheme.primary
                    hoverColor: root.scheme.primaryHover
                    iconColor: root.scheme.onPrimary
                    onClicked: Player.togglePlayback()
                }
                TransportButton {
                    anchors.verticalCenter: parent.verticalCenter
                    scheme: root.scheme
                    effect: TransportButton.NudgeRight
                    symbol: "skip_next"
                    hoverShape: "arrow"
                    hoverAngle: 90
                    size: 28
                    iconSize: 20
                    enabled: Player.canSkipForward
                    tooltip: qsTr("Next song")
                    onClicked: Player.skipForward()
                    alwaysFilled: true
                }
            }

            Row {
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                spacing: 2

                IconButton {
                    id: star
                    anchors.verticalCenter: parent.verticalCenter
                    // a file of the person's own cannot be saved to spotify
                    visible: Player.hasSong && !Player.currentSong.isLocalFile
                    scheme: root.scheme
                    symbol: "star"
                    toggled: root.saved
                    size: 28
                    iconSize: 18
                    iconColor: root.saved ? root.scheme.primary : root.scheme.onSurfaceVariant
                    tooltip: root.saved ? qsTr("Remove from Songs") : qsTr("Save to Songs")
                    onClicked: {
                        if (!root.saved) {
                            UiState.burst(star, "hearts")
                        }
                        Library.toggleSaved(Player.currentSong)
                    }
                }
                VolumeControl {
                    anchors.verticalCenter: parent.verticalCenter
                    scheme: root.scheme
                }
            }
        }
    }
}
