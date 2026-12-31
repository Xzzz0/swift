pragma ComponentBehavior: Bound
import QtQuick
import Swift

// the immersive player's backdrop (ArtworkBackdrop): the cover's palette
// poured into a slow fluid that swells with the bass. the field is drawn
// small, blurred there, and stretched over the window, so the blur costs next
// to nothing and the window-sized pass is one texture read. it redraws at
// 30 hz only while music plays; with the living backdrop off, or reduced
// motion, it is one still frame that changes only with the cover.
Item {
    id: root

    /// the backdrop is on screen, so it may move
    property bool shown: true
    /// the bass as the field swells with it, 0 to about 1; 0 while it holds
    readonly property real bass: flows ? clock.energy.y : 0

    readonly property bool flows: Settings.livingBackdrop && !Appearance.reduceMotion
    // the blur radius is the standard deviation, in points; the field is drawn
    // at the scale that makes it about two texels, where a 13-tap blur covers it
    readonly property real sigma: Settings.backdropBlur
    readonly property real renderScale: sigma > 2 ? Math.max(1 / 8, 2 / sigma) : 1
    readonly property size textureSize: Qt.size(Math.max(1, Math.ceil(width * renderScale)),
                                                Math.max(1, Math.ceil(height * renderScale)))

    function shadeOf(palette: var, index: int): color {
        return palette.length > 0 ? palette[index % palette.length] : Appearance.colors.primary
    }

    // a new cover's colours wipe over the old ones the moment they are known
    // (a skip's neighbours are worked out ahead, so that is the press):
    // left to right going forward, right to left going back. the wipe shows
    // the new colours whole, not the fade the rest of the player does.
    // both lists are set by hand, never bound, so the old ones are still
    // there when the new arrive
    property var before: []
    property var after: []
    property real sweep: 1
    property real direction: 1

    Component.onCompleted: {
        after = PlayerStyle.targetPalette
        before = after
    }

    NumberAnimation {
        id: sweeping
        target: root
        property: "sweep"
        from: 0
        to: 1
        duration: 1000
        easing.type: Easing.OutQuad
    }

    Connections {
        target: PlayerStyle
        function onRetargeted(sweep: bool) {
            sweeping.stop()
            // mid-wipe, the next one starts over what was coming in
            root.before = sweep && !Appearance.reduceMotion ? root.after : PlayerStyle.targetPalette
            root.after = PlayerStyle.targetPalette
            root.direction = Player.steppedBack ? -1 : 1
            root.sweep = 1
            if (sweep && !Appearance.reduceMotion) {
                sweeping.restart()
            }
        }
    }

    BackdropClock {
        id: clock
        running: root.flows && root.shown && root.visible
        playing: Player.playing
        reactivity: Settings.backdropReactivity
    }

    Rectangle {
        anchors.fill: parent
        color: "#020203"
    }

    ShaderEffect {
        id: field
        anchors.fill: parent

        property size itemSize: Qt.size(width, height)
        // the still field is the moment the mac app picked for it
        property real time: root.flows ? clock.time : 37
        property vector4d energy: root.flows ? clock.energy : Qt.vector4d(0, 0, 0, 0)
        property real lead: root.flows ? clock.lead : 0
        property color c0: root.shadeOf(root.after, 0)
        property color c1: root.shadeOf(root.after, 1)
        property color c2: root.shadeOf(root.after, 2)
        property color c3: root.shadeOf(root.after, 3)
        property color c4: root.shadeOf(root.after, 4)
        property color o0: root.shadeOf(root.before, 0)
        property color o1: root.shadeOf(root.before, 1)
        property color o2: root.shadeOf(root.before, 2)
        property color o3: root.shadeOf(root.before, 3)
        property color o4: root.shadeOf(root.before, 4)
        property real sweep: root.sweep
        property real dir: root.direction

        fragmentShader: "qrc:/shaders/liquid_backdrop.frag.qsb"
    }

    ShaderEffectSource {
        id: fieldTexture
        anchors.fill: parent
        sourceItem: field
        hideSource: true
        visible: false
        smooth: true
        textureSize: root.textureSize
    }

    ShaderEffect {
        id: across
        anchors.fill: parent

        property variant source: fieldTexture
        property vector2d texelStep: Qt.vector2d(1 / root.textureSize.width, 0)
        property real sigma: root.sigma * root.renderScale

        fragmentShader: "qrc:/shaders/backdrop_blur.frag.qsb"
    }

    ShaderEffectSource {
        id: acrossTexture
        anchors.fill: parent
        sourceItem: across
        hideSource: true
        visible: false
        smooth: true
        textureSize: root.textureSize
    }

    ShaderEffect {
        id: down
        anchors.fill: parent

        property variant source: acrossTexture
        property vector2d texelStep: Qt.vector2d(0, 1 / root.textureSize.height)
        property real sigma: root.sigma * root.renderScale

        fragmentShader: "qrc:/shaders/backdrop_blur.frag.qsb"
    }

    ShaderEffectSource {
        id: blurred
        anchors.fill: parent
        sourceItem: down
        hideSource: true
        visible: false
        smooth: true
        textureSize: root.textureSize
    }

    ShaderEffect {
        anchors.fill: parent

        property variant source: blurred

        fragmentShader: "qrc:/shaders/backdrop_composite.frag.qsb"
    }
}
