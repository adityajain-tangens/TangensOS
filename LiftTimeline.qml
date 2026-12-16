import QtQuick
import "LiftKeyframes.js" as LiftKeyframes

// A lift timeline on its own (LiftKeyframes.js), for something that lifts with the components but isn't one: a group's
// title (Workspace.qml). It's always lifted from the same side, so it doesn't turn from one side to another like
// ComponentFrame's does.
QtObject {
    id: lift

    // The timeline it's playing, and how far in (ms). At first, at its end: lying flat
    property string timeline: "letGo"
    property real time: LiftKeyframes.durationOf("letGo")
    property real duration: LiftKeyframes.durationOf("letGo")
    // What it had when the timeline started, and how far that was from the timeline's start
    property var heldLook: LiftKeyframes.restLook()
    property var lookDiff: ({})
    readonly property var look: LiftKeyframes.lookOf(timeline, time, heldLook, lookDiff, duration)
    // How much bigger it's drawn, raised toward you by how high it is on average (like ComponentFrame's liftScale)
    readonly property real scale: 1024 / (1024 - Math.max(-900, Math.min(900, (look.liftNear + look.liftFar) / 2)))

    property NumberAnimation animation: NumberAnimation { target: lift; property: "time" }
    property Timer later: Timer { onTriggered: lift.play("press") }

    // Plays a timeline from its start, carrying on from how it looks now
    function play(name) {
        const now = Object.assign({}, look)
        animation.stop()
        const begin = LiftKeyframes.evaluate(name, 0, now)
        const d = {}
        for (const key in begin)
            d[key] = now[key] - begin[key]
        heldLook = now
        lookDiff = d
        timeline = name
        duration = LiftKeyframes.durationOf(name)
        time = 0
        animation.to = duration
        animation.duration = duration
        animation.start()
    }
    // Plays Press after this long (ms)
    function press(delay) {
        later.stop()
        if (delay > 0) {
            later.interval = delay
            later.start()
        } else {
            play("press")
        }
    }
    // At the end of Press at once: lifted, as if it had been all along
    function hold() {
        later.stop()
        animation.stop()
        heldLook = LiftKeyframes.restLook()
        lookDiff = {}
        timeline = "press"
        duration = LiftKeyframes.durationOf("press")
        time = duration
    }
    // Plays Let go, if it was lifted
    function letGo() {
        later.stop()
        if (timeline === "press")
            play("letGo")
    }
}
