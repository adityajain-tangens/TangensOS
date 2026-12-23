import QtQuick
import QtQuick.Effects
import "LensMath.js" as LensMath

// The lens: a small glass ball at the bottom left of the window, like the prototype's (its lens/ folder).
// It's there while components are maximized (MaximizedViewItem), once the first one has finished growing, and gone
// as soon as they start shrinking back. Clicking it goes back out to the workspace, like clicking outside them.
// It's drawn by its own shader (shaders/lens.frag): the whole workspace (capture) seen as through a lit crystal ball.
// While the pointer is on it, it grows into a large sphere (grown), opened on your group, where you
// can look around: drag (or two fingers on the trackpad) to move, pinch (or the mouse wheel) to zoom in steps. What it's
// looking at is seen there sharp and live (sharpCapture), the rest from the picture taken when it came.
// Its geometry is in LensMath.js.
// It fills the window, like TopMostViewItem. Where it has nothing, clicks go through to what's underneath.
Item {
    id: lens

    // The maximized components it goes back out from
    required property MaximizedViewItem maximizedView
    // The workspace it shows
    required property Workspace workspace

    // True while the pointer is on the glass (not once it's hushed)
    readonly property bool pointed: hover.hovered && !hushed
    // True while it's being dragged or pinched, or a component is carried out of it (until its picture is back in it)
    readonly property bool held: panDrag.active || pinch.active || carried !== null
    // True once the pointer has rested on it, until a moment after it has left it (restWait, leaveWait)
    property bool rested: false
    // While it's open, it grows into the large sphere, or stays it (grown). A drag that slips past its edge doesn't close
    // it. Closed, nothing in it is hovered.
    readonly property bool open: rested || held
    onOpenChanged: if (!open) hoverFrame(null)
    // True after a click on a component in it, or one dropped out of it, until the pointer has left it: it stays closed, so
    // it doesn't open again right there, like the prototype's (lens.js hush)
    property bool hushed: false

    // The pointer comes onto it: it only swells a little (growTo) until the pointer has rested on it for a moment, so going
    // past it doesn't open it. Back on it while it's still large, it opens again at once. The pointer leaves it: it stays
    // open a moment longer, so slipping off it doesn't close it. Like the prototype's (lens.js enter(), leave()).
    onPointedChanged: {
        if (pointed) {
            leaveWait.stop()
            if (grown > 0.25)
                rested = true
            else
                restWait.start()
        } else {
            restWait.stop()
            leaveWait.start()
        }
    }
    // How long those moments are, in milliseconds (the prototype's, config.js BIG QUICK and LEAVE)
    Timer { id: restWait; interval: 90; onTriggered: lens.rested = true }
    Timer { id: leaveWait; interval: 160; onTriggered: lens.rested = false }
    // Closes it now, without that moment, until the pointer has left it if it's on it
    function closeNow() {
        hushed = hover.hovered
        rested = false
    }

    // The component under the pointer in the large sphere, or null. The sphere draws a strong glow round it
    // (shaders/lens.frag), like the prototype's. The maximized ones count, in their places. Nothing is, while what's
    // seen is being dragged or pinched.
    property ComponentFrame hoveredFrame: null
    // Where the pointer was last in the window, while it's on the sphere, to look again when what's seen moves under it
    property point pointerAt
    function hoverFrame(frame) {
        if (frame === hoveredFrame)
            return
        hoveredFrame = frame
        // Its glow goes over to it at once; when there's none, the last one's fades out where it was
        if (frame !== null)
            glowedFrame = frame
    }
    // The one whose glow is drawn: the hovered one, or while its glow fades out, the last one
    property ComponentFrame glowedFrame: null
    // How much of that glow is seen, 0..1: it comes and goes in about a third of a second, like the prototype's (a
    // spring that doesn't overshoot, lens.js hl)
    property real hoveredGlow: hoveredFrame !== null ? 1 : 0
    Behavior on hoveredGlow { NumberAnimation { duration: 350; easing.type: Easing.OutQuad } }
    // The component at this point in the window, in the large sphere, or null: through its bend
    // (LensMath.toWorkspace()), as large as it is now. The maximized ones count, in their places. Nothing until it bends
    // all like the large sphere (big, about 80% grown): only from then on is what's seen exactly what's found here. Off the
    // sphere, nothing; and where the small ball is, nothing: that spot is always the button back out to the workspace, like
    // the prototype's (its button), open or not, so a click there never goes to a component.
    function frameAt(windowPoint) {
        if (sphere.big < 1 || Math.hypot(windowPoint.x - sphere.center.x, windowPoint.y - sphere.center.y) >= sphere.radius
                || Math.hypot(windowPoint.x - smallCenter.x, windowPoint.y - smallCenter.y) < smallRadius)
            return null
        const p = LensMath.toWorkspace(windowPoint, sphere.center, sphere.radius, seen)
        const all = workspace.frames().concat(Array.from(maximizedView.frames))
        return all.find(f => p.x >= f.area.x && p.x < f.area.x + f.area.width
                             && p.y >= f.area.y && p.y < f.area.y + f.area.height) ?? null
    }
    // Looks at what's under the pointer (pointerAt): hovered while the pointer is on it, it's open, and what's seen isn't
    // being dragged or pinched, nor a component carried
    function lookUnderPointer() {
        hoverFrame(hover.hovered && open && !panDrag.active && !pinch.active ? frameAt(pointerAt) : null)
    }

    // A component carried out of the large sphere, like the prototype's (lens/lens-drag.js): pressed on and dragged, a
    // picture of it lifts out from where it's seen there and follows the pointer, held where it was pressed, its place in
    // the sphere greyed meanwhile (what's seen doesn't move: it's taken, not carried along). Let go, the picture goes
    // back into its place. (Dropping it beside the one you're on comes next.) Not the maximized ones: pressed on one of
    // them, a drag moves what's seen, as on the glass itself.
    // The one carried, or null
    property ComponentFrame carried: null
    // Where it was seen in the sphere when it was picked up, in the window (pickUp()). What's seen doesn't move while it's
    // carried, so that's also where its picture goes back to.
    property rect carriedSeen
    // The picture's size in the hand, and the spot on it the pointer holds (where it was pressed, on it)
    property size carriedSize
    property point carriedHold
    // Where the pointer is, in the window, while it's carried
    property point carriedAt
    // How far its picture has lifted out: 0 where it was seen, 1 in the hand
    property real carriedLift: 0
    // True while its picture goes back into its place, let go
    property bool puttingBack: false
    // Its place in the sphere greyed (shaders/lens.frag): the one picked up last, fading in as it lifts out, and out once
    // its picture is back. A fifth of a second, like the prototype's (a spring, lens.js dm).
    property ComponentFrame greyedFrame: null
    property bool greyed: false
    property real carriedGrey: greyed ? 1 : 0
    Behavior on carriedGrey { NumberAnimation { duration: 200; easing.type: Easing.OutQuad } }
    // Where its picture is, in the window: from where it was seen to in the hand at the pointer, as it lifts out
    readonly property rect pictureRect: {
        const hand = Qt.rect(carriedAt.x - carriedHold.x, carriedAt.y - carriedHold.y, carriedSize.width, carriedSize.height)
        const s = carriedSeen, k = carriedLift
        return Qt.rect(s.x + (hand.x - s.x) * k, s.y + (hand.y - s.y) * k,
                       s.width + (hand.width - s.width) * k, s.height + (hand.height - s.height) * k)
    }

    // Picks this component up, pressed at `pressAt` in the window, the pointer now at `pointer`
    function pickUp(frame, pressAt, pointer) {
        const a = frame.area
        // Where on it it was pressed: this share of the way across, and down
        const p = LensMath.toWorkspace(pressAt, sphere.center, sphere.radius, seen)
        const across = Math.min(1, Math.max(0, (p.x - a.x) / a.width))
        const down = Math.min(1, Math.max(0, (p.y - a.y) / a.height))
        // How many window pixels each of its workspace pixels takes there: the scale it's seen at, less as the globe gathers
        // what's farther from the middle (LensMath.globe()). So it's seen this big, with that spot under the press.
        const fromMiddle = Math.min(1, Math.hypot(pressAt.x - sphere.center.x, pressAt.y - sphere.center.y) / sphere.radius)
        const k = seen.scale / LensMath.globe(fromMiddle)
        const seenWidth = a.width * k, seenHeight = a.height * k
        carriedSeen = Qt.rect(pressAt.x - across * seenWidth, pressAt.y - down * seenHeight, seenWidth, seenHeight)
        // In the hand, flat: about 220 pixels on its longer side, keeping its shape, but at most 1.6 times and at least
        // half the size it was seen at (the prototype's)
        const hand = Math.min(1.6, Math.max(0.5, 220 / Math.max(1, seenWidth, seenHeight)))
        carriedSize = Qt.size(seenWidth * hand, seenHeight * hand)
        carriedHold = Qt.point(across * carriedSize.width, down * carriedSize.height)
        carriedAt = pointer
        carriedOutside = false
        carried = frame
        greyedFrame = frame
        greyed = true
        puttingBack = false
        // Lifting out: from where it was seen, in about a fifth of a second (the prototype's 220 ms, its ease)
        liftEase.stop()
        liftEase.from = 0
        liftEase.to = 1
        liftEase.duration = 220
        liftEase.start()
    }
    // Let go: where room was made for it beside the one shown (MaximizedViewItem dropInRoom()), it's shown there, growing
    // from its picture, and the sphere closes until the pointer has left it, like the prototype's; anywhere else, it's put
    // back (putBack())
    function letGo() {
        const at = mapToItem(maximizedView, pictureRect.x, pictureRect.y)
        if (!maximizedView.dropInRoom(carried, Qt.rect(at.x, at.y, pictureRect.width, pictureRect.height))) {
            putBack()
            return
        }
        // It's shown now: its picture is gone at once, its place in the sphere no longer greyed. Closed until the pointer
        // has left it, if it's still on it (dropped out of it, it already has). A new picture of the workspace, which it
        // has left.
        liftEase.stop()
        carried = null
        carriedOutside = false
        greyed = false
        closeNow()
        lookUnderPointer()
        capture.scheduleUpdate()
    }
    // Its picture goes back into its place, fading out, in about a quarter of a second (the prototype's 260 ms), and any
    // room made for it beside the one shown is taken away
    function putBack() {
        maximizedView.previewDrop(null, Qt.point(0, 0))
        carriedOutside = false
        puttingBack = true
        liftEase.stop()
        liftEase.from = carriedLift
        liftEase.to = 0
        liftEase.duration = 260
        liftEase.start()
    }
    NumberAnimation {
        id: liftEase
        target: lens
        property: "carriedLift"
        // The prototype's ease (config.js EASE): quick, then a long soft landing
        easing.type: Easing.BezierSpline
        easing.bezierCurve: [0.22, 0.8, 0.24, 1, 1, 1]
        onFinished: {
            if (!lens.puttingBack)
                return
            // Back in its place: what's under the pointer is hovered again
            lens.carried = null
            lens.greyed = false
            lens.puttingBack = false
            lens.lookUnderPointer()
        }
    }
    // What's seen moved under the pointer (a glide, two fingers on the trackpad, the sphere growing): what's under it may be
    // another one
    onSeenChanged: lookUnderPointer()

    // The small glass ball's size and place, like the prototype's (config.js GLASS): 82 pixels across,
    // 24 pixels in from the left, its middle 48 pixels above the bottom
    readonly property real smallRadius: 41
    readonly property point smallCenter: Qt.point(24 + smallRadius, height - 48)
    // The large sphere's, like the prototype's (config.js BIG): its middle one small radius up and to the right of the
    // small one's (SHIFT), and its top a quarter of the way down the window (TOP), so it's about three quarters of the
    // window tall, past the window's left and bottom edges
    readonly property point bigCenter: Qt.point(smallCenter.x + smallRadius, smallCenter.y - smallRadius)
    readonly property real bigRadius: Math.max(smallRadius * 2, bigCenter.y - height * 0.25)
    // While a component carried out of it is outside it, it's smaller, so what's behind it is easy to reach, like the
    // prototype's (lens.js setBig()): half as big (never smaller than the small ball), still seeing the same, only
    // smaller. It's just less grown (halfWay), so it stays in its corner. Back over it, or let go to go back, it grows whole
    // again.
    property bool carriedOutside: false
    readonly property bool halfOpen: carried !== null && carriedOutside && !puttingBack
    // How far it's grown when it's half as big as the large sphere
    readonly property real halfWay: Math.log(Math.max(smallRadius * 1.01, bigRadius / 2) / smallRadius)
                                    / Math.log(bigRadius / smallRadius)

    // How far the glass has grown: 0 the small ball, 1 the large sphere. Its place, its size, how it bends (sphere) and what
    // it sees (seen) all follow from this one number, so they always go together, whatever it grows or shrinks from and to.
    property real grown: 0
    // How far it's grown when it only swells under the pointer, before it opens (the prototype's, config.js BIG SWELL)
    readonly property real swell: 0.07
    // How far it should be grown: small, swelling under the pointer, the large sphere while it's open, or half as big while a
    // component carried out of it is outside it. It goes there from wherever it is now.
    readonly property real growTo: open ? (halfOpen ? halfWay : 1) : pointed ? swell : 0
    onGrowToChanged: {
        // Each time it starts growing from the small ball, it looks at your group again. Growing again while it's still
        // shrinking, it keeps looking where it was.
        if (grown === 0)
            lookAt(LensMath.fitCamera(groupArea, seeBox, bigCenter, 1.2))
        growEase.stop()
        growEase.to = growTo
        if (growTo > 0) {
            // Growing, or to half as big and back: quick, then a long soft landing (the prototype's spring, lens.js big.w,
            // as a curve: it's nearly there after half a second)
            growEase.duration = 800
            growEase.easing.bezierCurve = [0.2, 0.05, 0.1, 0.95, 1, 1]
        } else {
            // Back to the small ball: a slow start and a soft end, 0.56 seconds from fully grown, less from less (the
            // prototype's, config.js BIG CLOSE)
            growEase.duration = 560 * (0.45 + 0.55 * grown)
            growEase.easing.bezierCurve = [0.72, 0, 0.38, 1, 1, 1]
        }
        growEase.start()
    }
    NumberAnimation {
        id: growEase
        target: lens
        property: "grown"
        easing.type: Easing.BezierSpline
        // Exactly there at the end: small again, it's 0, which is when it lets go of its sharp pictures (sharpArea)
        onFinished: lens.grown = to
    }

    // The glass as it is now, grown this far (LensMath.sphereAt()): its middle and radius in the window, how much it bends
    // like the large sphere (big), and how much everything behind it is veiled (veil, Main.qml)
    readonly property var sphere: LensMath.sphereAt(grown, smallCenter, smallRadius, bigCenter, bigRadius)
    readonly property real radius: sphere.radius
    readonly property point center: sphere.center
    // What it sees now, grown this far (LensMath.viewAt()): from the small ball's view to the large sphere's camera
    readonly property var seen: LensMath.viewAt(grown, sphere, smallRadius, smallViewCenter, smallViewRadius,
                                                { center: camCenter, scale: camScale })
    // Room kept around it on every side for the shadow it casts (shaders/lens.frag): the large sphere's reaches about 110
    // pixels past it
    readonly property real shadowRoom: 44 + 76 * sphere.big
    // Where the ball is in the window. The edge thumbnails (MaximizedComponentsViewItem) stay hidden while the
    // pointer is on it.
    readonly property rect area: Qt.rect(center.x - radius, center.y - radius, radius * 2, radius * 2)

    // False to never show it. It's still here then, as it's what keeps the maximized components' stand-ins hidden from the
    // window (standInCapture).
    readonly property bool lensOn: false

    // True while it's shown: once the first one has grown, and while there's still one maximized (deleting the last
    // one with its X button leaves none)
    readonly property bool shown: lensOn && maximizedView.arrived && maximizedView.frames.length > 0
    // Each time it comes, a new picture of the workspace; and after going over to another component, as the one you
    // were on is back on the workspace and the new one has left it
    onShownChanged: if (shown) capture.scheduleUpdate()
    Connections {
        target: lens.maximizedView
        function onSwitched() { capture.scheduleUpdate() }
    }

    // The part of the workspace it takes a picture of, at full size: the area around all its components, with some
    // background past them on every side
    readonly property rect mapArea: {
        const b = workspace.components.bounds, margin = 120
        return Qt.rect(b.x - margin, b.y - margin, b.width + 2 * margin, b.height + 2 * margin)
    }
    // Where the glass looks small and large, on the workspace at full size; on the way, between the two (seen).
    // Small: the middle of all the components; with no bending, its rim would reach 40% of the picture's longer side from it,
    // so it shows them all.
    readonly property point smallViewCenter: Qt.point(mapArea.x + mapArea.width / 2, mapArea.y + mapArea.height / 2)
    readonly property real smallViewRadius: 0.4 * Math.max(mapArea.width, mapArea.height)
    // Large: through its camera (camCenter, camScale), which opens on the group of the component you're on
    // (Workspace.qml groupOf()), or of each when two are maximized, with 40 pixels around it, fitted in the clearest
    // part of the sphere (seeBox), like the prototype's (lens.js fitVL)
    readonly property rect groupArea: {
        let all = null
        for (const frame of maximizedView.frames)
            for (const member of workspace.groupOf(frame))
                all = all === null ? member.area : workspace.unite(all, member.area)
        if (all === null)
            return mapArea
        return Qt.rect(all.x - 40, all.y - 40, all.width + 80, all.height + 80)
    }
    // The clearest part of the large sphere, in the window, where what you zoom to is fitted
    readonly property rect seeBox: LensMath.seeBox(bigCenter, bigRadius, width, height)

    // The large sphere's camera: the spot on the workspace at its middle, and how many window pixels a workspace pixel
    // takes there (LensMath.js)
    property point camCenter
    property real camScale: 1
    // How far toward its group the closest zoom level reaches from the component it's on: 0 is just the component,
    // 1 its whole group. At 0.3 it's mostly the component, with its neighbours peeking in.
    readonly property real focusShare: 0.3

    // Look here at once
    function lookAt(camera) {
        glide.stop()
        camCenter = camera.center
        camScale = camera.scale
    }
    // Move what's seen by this many window pixels, with the pointer
    function panBy(dx, dy) {
        glide.stop()
        camCenter = Qt.point(camCenter.x - dx / camScale, camCenter.y - dy / camScale)
    }
    // One zoom level in or out (LensMath.ladder()), around the spot under this point in the window
    function step(inward, windowPoint) {
        const now = glide.running ? glideTo : { center: camCenter, scale: camScale }
        const p = LensMath.toWorkspace(windowPoint, bigCenter, bigRadius, now)
        const cameras = LensMath.ladder(p, groups(), mapArea, seeBox, bigCenter, focusShare)
        const next = inward ? cameras.find(c => c.scale > now.scale * 1.1)
                            : cameras.slice().reverse().find(c => c.scale < now.scale / 1.1)
        if (next === undefined)
            return
        glideFrom = { center: camCenter, scale: camScale }
        glideTo = next
        glide.restart()
    }
    // The groups on the workspace, each a list of its components' areas: the maximized ones' (with them in it), then
    // the others (Workspace.qml allGroups(), which leaves the maximized ones out)
    function groups() {
        const out = [], taken = []
        for (const frame of maximizedView.frames) {
            if (taken.includes(frame))
                continue
            const group = workspace.groupOf(frame)
            taken.push(...group)
            out.push(group.map(f => f.area))
        }
        for (const group of workspace.allGroups()) {
            const left = group.filter(f => !taken.includes(f))
            if (left.length > 0)
                out.push(left.map(f => f.area))
        }
        return out
    }

    // Gliding from one zoom level to the next: quick, and even to the eye (the scale changes by equal ratios)
    property var glideFrom: ({ center: Qt.point(0, 0), scale: 1 })
    property var glideTo: ({ center: Qt.point(0, 0), scale: 1 })
    property real glided: 0
    onGlidedChanged: {
        const k = glided
        camScale = Math.exp(Math.log(glideFrom.scale) + (Math.log(glideTo.scale) - Math.log(glideFrom.scale)) * k)
        camCenter = Qt.point(glideFrom.center.x + (glideTo.center.x - glideFrom.center.x) * k,
                             glideFrom.center.y + (glideTo.center.y - glideFrom.center.y) * k)
    }
    NumberAnimation {
        id: glide
        target: lens
        property: "glided"
        from: 0
        to: 1
        duration: 260
        easing.type: Easing.OutCubic
    }

    // The part of the workspace the sharp pictures show (sharpCapture, sharpStandInCapture), at full size, from when it
    // starts growing until it's small again: what the large sphere is looking at through the part of it in the window, out
    // to 85% of its radius. Past that it's squeezed so small that the coarse pictures are enough. It follows the camera as it moves.
    readonly property rect sharpArea: grown > 0
        ? LensMath.sharpArea(bigCenter, bigRadius, { center: camCenter, scale: camScale }, width, height, mapArea, 0.85)
        : Qt.rect(0, 0, 0, 0)
    // True while there are sharp pictures to use: it isn't small, and some of what it's looking at is on the workspace
    readonly property bool sharpOn: sharpArea.width > 0 && sharpArea.height > 0
    // Their size, in pixels: as many as the screen shows of that part in the sphere's middle (its size at the camera's
    // scale, times the screen's pixels per point), so it's as sharp there as the screen. At most 4096 across or down,
    // keeping its shape. Rounded up to steps of 64 pixels: the size hardly changes as the camera moves (zooming in, the
    // part gets smaller as each of its pixels gets bigger), and this way the pictures aren't made anew for every
    // pixel it does change.
    readonly property size sharpTextureSize: {
        const w = sharpArea.width * camScale * Screen.devicePixelRatio
        const h = sharpArea.height * camScale * Screen.devicePixelRatio
        const k = Math.min(1, 4096 / Math.max(1, w, h))
        const step = (v) => Math.max(64, Math.ceil(v * k / 64) * 64)
        return Qt.size(step(w), step(h))
    }

    // The size of the pictures of it: at most 1536 pixels across or down, keeping its shape
    readonly property size mapTextureSize: {
        const k = 1536 / Math.max(1, mapArea.width, mapArea.height)
        return Qt.size(Math.max(1, Math.round(mapArea.width * k)), Math.max(1, Math.round(mapArea.height * k)))
    }

    // The ball, with its shadow room around it. Only the ball itself takes the pointer (containmentMask).
    Item {
        id: orb
        width: (lens.radius + lens.shadowRoom) * 2
        height: width
        x: lens.center.x - width / 2
        y: lens.center.y - height / 2
        // Gone at once when it's no longer shown; fades in when it is
        visible: lens.shown
        opacity: lens.shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

        // Only the round ball counts as being on it, not the corners of its square, nor the shadow room
        containmentMask: QtObject {
            function contains(point: point): bool {
                return Math.hypot(point.x - orb.width / 2, point.y - orb.height / 2) < lens.radius
            }
        }

        // The glass, drawn pixel by pixel by shaders/lens.frag, over the whole item: the ball, and the room around it
        // for its shadow. Each property here reaches the shader as the value with the same name.
        ShaderEffect {
            anchors.fill: parent
            fragmentShader: "qrc:/shaders/lens.frag.qsb"
            // The ball's radius, in pixels
            property real radius: lens.radius
            // The item's size, in pixels
            property size itemSize: Qt.size(width, height)
            // What's seen through it: the picture of the workspace, and where on the workspace that is, at full size
            property var map: capture
            // ... and the maximized components in their places, laid over it
            property var standIns: standInCapture
            property rect mapRect: lens.mapArea
            // ... and the same two again, sharp and live, of just the part the large sphere is looking at, used over
            // those where they reach (sharpCapture, sharpStandInCapture)
            property var sharpMap: sharpCapture
            property var sharpStandIns: sharpStandInCapture
            property rect sharpRect: lens.sharpArea
            // ... more and more as it grows, so they don't appear, or go, all at once
            property real sharpOn: lens.sharpOn ? lens.sphere.big : 0
            // The component under the pointer (glowedFrame), for its glow: where it is on the workspace, its corners
            // there (a maximized one's as on the workspace), its group's glow colour, and how much of it is seen
            property rect hoveredRect: lens.glowedFrame !== null ? lens.glowedFrame.area : Qt.rect(0, 0, 0, 0)
            property real hoveredCorner: lens.glowedFrame === null ? 0
                : lens.glowedFrame.maximized ? lens.glowedFrame.workspaceRadius : lens.glowedFrame.radius
            property color hoveredColor: lens.glowedFrame !== null ? lens.glowedFrame.glowColor : "white"
            property real hoveredGlow: lens.glowedFrame !== null ? lens.hoveredGlow : 0
            // The one carried out of it (greyedFrame), for its place to be greyed: where it is on the workspace, its
            // corners there, and how grey
            property rect carriedRect: lens.greyedFrame !== null ? lens.greyedFrame.area : Qt.rect(0, 0, 0, 0)
            property real carriedCorner: lens.greyedFrame !== null ? lens.greyedFrame.radius : 0
            property real carriedGrey: lens.greyedFrame !== null ? lens.carriedGrey : 0
            // Where the glass looks, on the workspace at full size: the spot at its middle, and how far from it its rim
            // would reach with no bending. The bend enlarges the middle of that and gathers what's farther out toward the
            // rim. Small: all the components; large: through its camera; between them on the way.
            property point viewCenter: lens.seen.center
            property real viewRadius: lens.seen.radius
            // The workspace's background (Workspace.qml), seen past the picture's edges
            property color ground: "#ebeef0"
            // 1 while the pointer is on it, below 0 while it's pressed. For now always 0: not on it.
            property real hover: 0
            // How lit it is: its shadow, rim, glint and the light it gathers. All of it; later it fades in as it arrives.
            property real lit: 1
            // How much it bends like the large sphere (a globe) rather than the small ball (a crystal ball): 0 when it's
            // small, sliding to 1 as it grows
            property real big: lens.sphere.big
        }

        // The pointer on the glass: it opens while it is (pointed). Each time it moves, what's under it.
        HoverHandler {
            id: hover
            cursorShape: Qt.PointingHandCursor
            onPointChanged: {
                lens.pointerAt = orb.mapToItem(lens, point.position.x, point.position.y)
                lens.lookUnderPointer()
            }
            onHoveredChanged: {
                // Left it: it may open again
                if (!hovered)
                    lens.hushed = false
                lens.lookUnderPointer()
            }
        }

        // Takes the press, so the click doesn't also land behind it on the maximized view's outside area.
        // A drag takes over from it (panDrag), so a drag isn't a click.
        // Open, a click on a component goes over to it (MaximizedViewItem switchTo()); on one already shown, it only
        // closes. A click on the glass itself, or on the small ball, goes back out to the workspace, to where it was.
        TapHandler {
            gesturePolicy: TapHandler.ReleaseWithinBounds
            onTapped: {
                const clicked = lens.open ? lens.hoveredFrame : null
                lens.closeNow()
                if (clicked === null) {
                    lens.maximizedView.hide()
                    return
                }
                if (!lens.maximizedView.frames.includes(clicked))
                    lens.maximizedView.switchTo(clicked)
            }
        }

        // Open, dragging moves what's seen with the pointer; or, started on a component (not a maximized one), carries it
        // (pickUp()), and let go, puts it back (putBack())
        DragHandler {
            id: panDrag
            target: null
            enabled: lens.open
            property point last
            // Dragging: nothing hovered; let go: what's under the pointer again
            onActiveChanged: {
                last = Qt.point(0, 0)
                if (active) {
                    // On what it was pressed, not where the pointer has got to since
                    const pressAt = lens.mapFromItem(null, centroid.scenePressPosition.x, centroid.scenePressPosition.y)
                    const pressed = lens.frameAt(pressAt)
                    if (pressed !== null && !lens.maximizedView.frames.includes(pressed))
                        lens.pickUp(pressed, pressAt, lens.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y))
                } else if (lens.carried !== null && !lens.puttingBack) {
                    lens.letGo()
                }
                lens.lookUnderPointer()
            }
            onCentroidChanged: {
                if (!active || lens.carried === null || lens.puttingBack)
                    return
                lens.carriedAt = lens.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y)
                // Out of the sphere, the maximized view makes room beside the one shown, on the side the pointer is
                // over (MaximizedViewItem previewDrop()); back over the sphere, none
                // Over it as it is now (whole, or half as big while the carried one is outside it)
                const overSphere = Math.hypot(lens.carriedAt.x - lens.center.x, lens.carriedAt.y - lens.center.y) < lens.radius
                lens.carriedOutside = !overSphere
                lens.maximizedView.previewDrop(overSphere ? null : lens.carried,
                                               lens.mapToItem(lens.maximizedView, lens.carriedAt.x, lens.carriedAt.y))
            }
            onActiveTranslationChanged: {
                if (!active || lens.carried !== null)
                    return
                lens.panBy(activeTranslation.x - last.x, activeTranslation.y - last.y)
                last = Qt.point(activeTranslation.x, activeTranslation.y)
            }
        }

        // Open, pinching zooms one level in or out each time it has gone this far (as a logarithm of the pinch)
        PinchHandler {
            id: pinch
            target: null
            enabled: lens.open
            property real stepScale: 1
            // Pinching: nothing hovered; done: what's under the pointer again
            onActiveChanged: {
                stepScale = 1
                lens.lookUnderPointer()
            }
            onActiveScaleChanged: {
                const moved = Math.log(activeScale / stepScale)
                if (Math.abs(moved) < 0.15)
                    return
                lens.step(moved > 0, lens.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y))
                stepScale = activeScale
            }
        }

        // Open: two fingers on the trackpad move what's seen; a mouse wheel zooms one level per turn, like the
        // workspace's (turns while it glides are left out, so one flick is one level). Only the wheel: clicks go past it.
        // It covers the ball's square, so it checks itself that the pointer is on the round ball; off it, the wheel
        // goes on to what's underneath.
        MouseArea {
            anchors.fill: parent
            enabled: lens.open
            acceptedButtons: Qt.NoButton
            onWheel: (wheel) => {
                if (Math.hypot(wheel.x - width / 2, wheel.y - height / 2) >= lens.radius) {
                    wheel.accepted = false
                    return
                }
                if (wheel.pixelDelta.x !== 0 || wheel.pixelDelta.y !== 0)
                    lens.panBy(wheel.pixelDelta.x, wheel.pixelDelta.y)
                else if (wheel.angleDelta.y !== 0 && !glide.running)
                    lens.step(wheel.angleDelta.y > 0, mapToItem(lens, wheel.x, wheel.y))
            }
        }
    }

    // The picture of the one carried out of the large sphere (carried), above it, so it can go anywhere in the window. Flat
    // from the start: it lifts out from where the component was seen, faint (60%), to in the hand, all of it; and fades
    // out going back. Like the prototype's (style.css .lens-drag): its corners, a soft shadow below it, a thin edge and a
    // faint glow in its group's colour. A live picture of the component on the workspace (ComponentSnapshotItem).
    Item {
        id: carriedPicture
        visible: lens.carried !== null
        x: lens.pictureRect.x
        y: lens.pictureRect.y
        width: lens.pictureRect.width
        height: lens.pictureRect.height
        opacity: lens.puttingBack ? lens.carriedLift : 0.6 + 0.4 * lens.carriedLift
        // Its corners: the component's own, shrunk with it to the picture's size
        readonly property real corner: lens.carried !== null ? lens.carried.radius * width / Math.max(1, lens.carried.width) : 0
        // Its group's glow colour
        readonly property color tint: lens.carried !== null ? lens.carried.glowColor : "white"

        // The shadow: wide and soft well below it, and close and tight just below it
        RectangularShadow {
            anchors.fill: parent
            offset.y: 14
            blur: 34
            radius: carriedPicture.corner
            color: Qt.rgba(10 / 255, 20 / 255, 40 / 255, 0.24)
        }
        RectangularShadow {
            anchors.fill: parent
            offset.y: 2
            blur: 6
            radius: carriedPicture.corner
            color: Qt.rgba(10 / 255, 20 / 255, 40 / 255, 0.14)
        }
        // The faint glow round it, in its group's colour
        RectangularShadow {
            anchors.fill: parent
            blur: 26
            radius: carriedPicture.corner
            color: Qt.alpha(carriedPicture.tint, 0.4)
        }
        ComponentSnapshotItem {
            anchors.fill: parent
            component: lens.carried
        }
        // The thin edge in its group's colour
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            radius: carriedPicture.corner
            border.width: 1.5
            border.color: Qt.alpha(carriedPicture.tint, 0.45)
        }
    }

    // What's seen in the glass: a picture of the whole workspace, the area around all its components, as it is at full
    // size (its zoom left out). Taken each time the lens comes (shown), as nothing on the workspace can change while
    // components are maximized; the maximized ones are out of it, so their places are empty. The workspace itself
    // stays as it is: it's only drawn once more, into the picture.
    // Shown in the window too, flat at the top left with a frame round it, while showCapture is on: to check what it took.
    Rectangle {
        visible: lens.showCapture
        x: capture.x - 4
        y: capture.y - 4
        width: capture.width + 8
        height: capture.height + 8
        color: "white"
        border.color: "#e5484d"
        border.width: 2
    }
    ShaderEffectSource {
        id: capture
        sourceItem: lens.workspace.contentLayer
        // Where on the workspace, at full size, and at most 1536 pixels across or down, keeping its shape (mapTextureSize).
        // Smaller copies of it are kept too (mipmap), so it stays smooth and doesn't shimmer squeezed into the ball.
        sourceRect: lens.mapArea
        textureSize: lens.mapTextureSize
        hideSource: false
        live: false
        mipmap: true
        visible: lens.showCapture
        x: 16
        y: 16
        width: 420
        height: width * lens.mapArea.height / Math.max(1, lens.mapArea.width)
    }

    // The maximized components, in their places on the workspace (Workspace.qml standInLayer), as a picture on its own,
    // laid over the workspace's in the glass. The same part of the workspace, at the same size. Hidden from the window:
    // only the glass shows them. Live, so the glass follows what's done in them (resizing, scrolling, typing); only
    // they are drawn again, not the whole workspace.
    ShaderEffectSource {
        id: standInCapture
        sourceItem: lens.workspace.standInLayer
        sourceRect: lens.mapArea
        textureSize: lens.mapTextureSize
        hideSource: true
        live: true
        mipmap: true
        visible: false
    }

    // Sharp pictures, while the glass is more than the small ball: the workspace (sharpCapture) and the maximized components
    // in their places (sharpStandInCapture), like the two above, but only of the part it's looking at (sharpArea), as sharp as the
    // screen (sharpTextureSize). The glass uses them over the coarse ones where they reach. Live: they're drawn again
    // whenever something in that part changes (a video playing, a page changing, typing in a maximized one) or the camera
    // moves, so what's in the middle of the sphere is always sharp and as it is now. Drawn at the size they're used at, so
    // with no smaller copies (mipmap), which would only be made anew each time for nothing.
    // Small, they show nothing (no sourceItem), so they cost nothing and keep no memory.
    // The stand-ins are hidden from the window by standInCapture above; this second picture of them still sees them.
    ShaderEffectSource {
        id: sharpCapture
        sourceItem: lens.sharpOn ? lens.workspace.contentLayer : null
        sourceRect: lens.sharpArea
        textureSize: lens.sharpTextureSize
        hideSource: false
        live: true
        visible: false
    }
    ShaderEffectSource {
        id: sharpStandInCapture
        sourceItem: lens.sharpOn ? lens.workspace.standInLayer : null
        sourceRect: lens.sharpArea
        textureSize: lens.sharpTextureSize
        hideSource: false
        live: true
        visible: false
    }

    // To check the picture: Cmd+Shift+L shows it flat at the top left of the window, and hides it again.
    // Only while the lens is being built; it goes once the workspace in the ball is done.
    property bool showCapture: false
    Shortcut {
        sequence: "Ctrl+Shift+L"
        // Even while a web page or a note has the keys
        context: Qt.ApplicationShortcut
        onActivated: {
            lens.showCapture = !lens.showCapture
            if (lens.showCapture)
                capture.scheduleUpdate()
        }
    }
}
