pragma ComponentBehavior: Bound
import QtQuick
import Swift

// material 3 segmented buttons, drawn the way end4 draws its tab groups: a
// pill track, and the choice as a filled pill that slides to the chosen
// segment with a little overshoot. a segment's hover and press tint lies
// under that pill, so the pill slides over it, not beneath.
Item {
    id: root

    property list<Segment> segments
    property int currentIndex: -1
    property MaterialScheme scheme: Appearance.colors
    property color trackColor: scheme.surfaceContainerHigh
    property color indicatorColor: scheme.secondaryContainer
    property color contentColor: scheme.onSurfaceVariant
    property color selectedContentColor: scheme.onSecondaryContainer
    property real segmentHeight: 36
    property real horizontalPadding: 14
    property real iconSize: 20
    /// 0 sizes each segment to its content
    property real segmentWidth: 0
    /// a segment with only a glyph unfolds sideways under the pointer to
    /// show its name, in place of a tooltip
    property bool expandOnHover: false
    readonly property real inset: 4

    /// a segment was chosen; the owner decides whether currentIndex follows
    signal activated(int index)

    implicitWidth: row.implicitWidth + 2 * inset
    implicitHeight: segmentHeight + 2 * inset

    // the pill slides from one segment to another. its first placement jumps
    // straight there, and so does a choice its owner settles as it is built
    // (the immersive player picks its panel in its own onCompleted): until
    // everything built with it has completed, nothing has been seen to move
    property Item selectedSegment: null
    property bool built: false
    property bool sliding: false
    property int placedIndex: -1
    Component.onCompleted: {
        placedIndex = currentIndex
        selectedSegment = currentIndex >= 0 ? repeater.itemAt(currentIndex) : null
        // a page replaced as soon as it was built takes this with it
        Qt.callLater(() => {
            if (root)
                root.built = true
        })
    }
    onCurrentIndexChanged: {
        const slides = built && placedIndex >= 0 && currentIndex >= 0
        // it sets off from wherever it is now, even halfway along a slide
        fromX = indicator.x
        fromWidth = indicator.width
        placedIndex = currentIndex
        selectedSegment = currentIndex >= 0 ? repeater.itemAt(currentIndex) : null
        if (slides) {
            // restarting stops it first, and a stop ends the slide
            slide.restart()
            sliding = true
        } else {
            slide.stop()
            sliding = false
        }
    }
    // the pill slides from where it set off to the chosen segment wherever
    // that is now: segments unfolding under the pointer move it on the way,
    // which restarted a slide aimed at each of its places, and the pill
    // wobbled after it
    property real fromX: 0
    property real fromWidth: 0
    property real progress: 1
    NumberAnimation {
        id: slide
        target: root
        property: "progress"
        from: 0
        to: 1
        duration: Appearance.motion(500)
        easing.type: Easing.BezierSpline
        easing.bezierCurve: Appearance.curves.expressiveDefaultSpatial
        onStopped: root.sliding = false
    }

    Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: root.trackColor
    }

    // each segment's hover and press tint, under the pill
    Repeater {
        id: tints
        model: repeater.count

        delegate: Rectangle {
            id: tint

            required property int index
            readonly property RippleButton segment: repeater.count > index ? repeater.itemAt(index) as RippleButton : null

            x: segment ? row.x + segment.x : 0
            y: root.inset
            width: segment ? segment.width : 0
            height: root.segmentHeight
            radius: height / 2
            color: segment && segment.hovered ? Appearance.fadeable(root.scheme.layer1Hover, "transparent")
                                              : Appearance.fadeable("transparent", root.scheme.layer1Hover)

            Behavior on color {
                ElementMoveFastColor {}
            }

            Ripple {
                id: ripple
                anchors.fill: parent
                cornerRadius: tint.radius
                color: root.scheme.layer1Active
            }

            Connections {
                target: tint.segment
                function onPressed() {
                    ripple.start(tint.segment.pressX, tint.segment.pressY)
                }
                function onReleased() {
                    ripple.release()
                }
                function onCanceled() {
                    ripple.release()
                }
            }
        }
    }

    Rectangle {
        id: indicator
        objectName: "selectionIndicator"

        readonly property Item target: root.selectedSegment

        readonly property real targetX: target ? row.x + target.x : 0
        readonly property real targetWidth: target ? target.width : 0

        visible: target !== null
        x: root.sliding ? root.fromX + (targetX - root.fromX) * root.progress : targetX
        y: root.inset
        width: root.sliding ? root.fromWidth + (targetWidth - root.fromWidth) * root.progress : targetWidth
        height: root.segmentHeight
        radius: height / 2
        color: root.indicatorColor
    }

    Row {
        id: row
        x: root.inset
        y: root.inset

        Repeater {
            id: repeater
            model: root.segments
            onItemAdded: (index, item) => {
                if (index === root.currentIndex) root.selectedSegment = item
            }
            onItemRemoved: (index, item) => {
                if (root.selectedSegment === item) root.selectedSegment = null
            }

            delegate: RippleButton {
                id: segment

                required property int index
                required property Segment modelData
                readonly property bool selected: index === root.currentIndex
                readonly property color foreground: selected ? root.selectedContentColor : root.contentColor

                width: root.segmentWidth > 0 ? root.segmentWidth : implicitWidth
                height: root.segmentHeight
                leftPadding: root.horizontalPadding
                rightPadding: root.horizontalPadding
                topPadding: 0
                bottomPadding: 0
                scheme: root.scheme
                enabled: modelData.enabled
                buttonRadius: height / 2
                colBackground: "transparent"
                // its tint and ripple are drawn under the pill (tints)
                colBackgroundHover: "transparent"
                rippleEnabled: false
                tooltip: root.expandOnHover ? "" : modelData.tooltip
                onClicked: root.activated(index)
                // unfolds to show its name while the pointer is on it
                readonly property bool unfolded: root.expandOnHover && hovered && modelData.text.length === 0
                                                 && modelData.tooltip.length > 0

                contentItem: Item {
                    // the name sits beside the row, not in it: a row passes
                    // over what starts with no width, and the name starts folded
                    implicitWidth: content.implicitWidth + nameBox.width
                    implicitHeight: content.implicitHeight

                    // the name, unfolding beside the glyph
                    Item {
                        id: nameBox
                        objectName: "segmentName"
                        x: content.x + content.width
                        anchors.verticalCenter: parent.verticalCenter
                        visible: root.expandOnHover && width > 0.5
                        clip: true
                        width: segment.unfolded ? name.implicitWidth : 0
                        height: name.implicitHeight

                        Behavior on width {
                            enabled: !Appearance.reduceMotion
                            ElementMove {}
                        }

                        StyledText {
                            id: name
                            leftPadding: 7
                            anchors.verticalCenter: parent.verticalCenter
                            text: segment.modelData.tooltip
                            font.pixelSize: Appearance.fontSize.smallie
                            font.weight: Font.Medium
                            color: segment.foreground
                            opacity: segment.unfolded ? 1 : 0

                            Behavior on opacity {
                                NumberAnimation { duration: Appearance.duration(160) }
                            }
                        }
                    }

                    Row {
                        id: content
                        x: (parent.width - parent.implicitWidth) / 2
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: segment.modelData.text.length > 0 ? 6 : 0

                        MaterialSymbol {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: segment.modelData.symbol.length > 0
                            text: segment.modelData.symbol
                            iconSize: root.iconSize
                            fill: segment.selected ? 1 : 0
                            color: segment.foreground

                            Behavior on color {
                                ElementMoveFastColor {}
                            }
                        }
                        StyledText {
                            anchors.verticalCenter: parent.verticalCenter
                            visible: segment.modelData.text.length > 0
                            text: segment.modelData.text
                            font.pixelSize: Appearance.fontSize.smallie
                            font.weight: Font.Medium
                            color: segment.foreground

                            Behavior on color {
                                ElementMoveFastColor {}
                            }
                        }
                    }
                }
            }
        }
    }
}
