.pragma library

// How a component moves as it's pressed, snapped to another one and let go (ComponentFrame.qml plays it), as designed
// in the snapping tool (SnappingTool.qml, started with --snapping-tool). Copied from it by hand: change both together.
//
// Four timelines: press, snap (dragged up against another component), letGo, and letGoSnapped. Each has rows of
// keyframes, one row per property. A keyframe: when (ms), its value, and the curve to the next one ([x1, y1, x2, y2],
// as in CSS's cubic-bezier()).
// A property a timeline has no keyframes for keeps the value it had when that timeline started. When a timeline starts
// from somewhere other than its own start (let go part way through the press, say), the difference fades out over it.
//
// Lift is how high each of two sides is, in px toward the viewer: the touched side (or the snapped one) and the
// opposite one. Each line between two Lift keyframes hinges on one edge and moves the other side (its anchor, a):
// "far" hinges on the opposite edge, so the touched (or snapped) side moves; "near" hinges on that side's edge, so the
// opposite side moves. A keyframe's value is how high the line arriving at it takes its side.
// The glow (Aditya's, shaders/glow.frag) is driven by the glow rows: its offset (on snap and letGoSnapped, X is away
// from the snapped side and Y along it), how far it reaches (blur: its reach times blur / 26), how far its box grows
// (spread) and how much of it shows (alpha). The shadow is black, under the component.

function k(t, v, c, a) {
    let kf = { t: t, v: v, c: c ?? [0.25, 0.1, 0.25, 1] }
    if (a)
        kf.a = a
    return kf
}

const anim = {
    press: {
        lift: [k(30, 0, [0.2, 0.8, 0.3, 1], "far"), k(160, 40, [0.4, 0, 0.2, 1], "near"), k(240, 40)],
        shadowY: [k(30, 0), k(240, 14)],
        shadowBlur: [k(30, 0), k(240, 26)],
        shadowAlpha: [k(30, 0), k(240, 0.35)],
        glowBlur: [k(0, 26)],
        glowAlpha: [k(30, 1), k(240, 0)]
    },
    snap: {
        // How far the component has glided into its snapped place, 0 to 1 (SnapManager.qml)
        glide: [k(0, 0, [0.2, 0.8, 0.3, 1]), k(150, 1)],
        lift: [k(0, 40, [0.2, 0.8, 0.3, 1], "far"), k(150, 0)],
        glowX: [k(0, 0), k(150, 12)],
        glowBlur: [k(0, 26), k(150, 30)],
        glowSpread: [k(0, 0), k(150, 6)],
        glowAlpha: [k(0, 0), k(150, 1)],
        shadowAlpha: [k(0, 0.35), k(150, 0)]
    },
    letGo: {
        lift: [k(0, 40, [0.4, 0, 0.2, 1], "near"), k(120, 0, [0.4, 0, 0.2, 1], "far"), k(200, 0)],
        shadowY: [k(0, 14), k(200, 0)],
        shadowBlur: [k(0, 26), k(200, 0)],
        shadowAlpha: [k(0, 0.35), k(200, 0)],
        glowBlur: [k(0, 26)],
        glowAlpha: [k(0, 0), k(200, 1)]
    },
    letGoSnapped: {
        lift: [k(0, 40, [0.4, 0, 0.2, 1], "near"), k(180, 0)],
        shadowAlpha: [k(0, 0)],
        glowX: [k(150, 12, [0.4, 0, 0.2, 1]), k(450, 0)],
        glowBlur: [k(150, 30), k(450, 26)],
        glowSpread: [k(150, 6), k(450, 0)],
        glowAlpha: [k(0, 1)]
    }
}

// Every property a component's look has, and what it is when nothing has set it
const identity = { liftNear: 0, liftFar: 0, shadowX: 0, shadowY: 0, shadowBlur: 0, shadowAlpha: 0,
                   glowX: 0, glowY: 0, glowBlur: 26, glowSpread: 0, glowAlpha: 1 }

// How far along the cubic Bézier curve [x1, y1, x2, y2] is at x (0 to 1)
function ease(curve, x) {
    if (x <= 0)
        return 0
    if (x >= 1)
        return 1
    const bezier = (a, b, t) => 3 * a * (1 - t) * (1 - t) * t + 3 * b * (1 - t) * t * t + t * t * t
    let low = 0, high = 1, t = x
    for (let i = 0; i < 24; i++) {
        t = (low + high) / 2
        if (bezier(curve[0], curve[2], t) < x)
            low = t
        else
            high = t
    }
    return bezier(curve[1], curve[3], t)
}

// A row's value at time t: its first keyframe's before it starts, its last one's after it ends
function rowValue(keys, t) {
    if (t <= keys[0].t)
        return keys[0].v
    for (let i = 0; i < keys.length - 1; i++) {
        const a = keys[i], b = keys[i + 1]
        if (t < b.t)
            return a.v + (b.v - a.v) * ease(a.c, (t - a.t) / Math.max(0.001, b.t - a.t))
    }
    return keys[keys.length - 1].v
}

// Which side a Lift line moves: "near" (the touched or snapped one) when it hinges on the far edge, else "far"
function liftSideOf(kf) {
    return (kf.a ?? "far") === "far" ? "near" : "far"
}

// How high the two sides are at time t, starting from how high they were (held). Each line starts from wherever its
// side is, so nothing jumps. The first keyframe's value is where the first line's side starts only when nothing held it.
function liftSides(keys, t, held) {
    let sides = { near: held.liftNear ?? 0, far: held.liftFar ?? 0 }
    const first = liftSideOf(keys[0])
    if ((first === "near" ? held.liftNear : held.liftFar) === undefined)
        sides[first] = keys[0].v
    for (let i = 0; i < keys.length - 1 && t > keys[i].t; i++) {
        const a = keys[i], b = keys[i + 1], side = liftSideOf(a), from = sides[side]
        sides[side] = t >= b.t ? b.v : from + (b.v - from) * ease(a.c, (t - a.t) / Math.max(0.001, b.t - a.t))
    }
    return sides
}

// When on press each side has finished lifting (ms): the end of the last line that moves it. A group's neighbour
// starts lifting once the side facing it has (SnapManager.qml).
function pressSideDone(side) {
    const keys = anim.press.lift
    let end = 0
    for (let i = 0; i < keys.length - 1; i++)
        if (liftSideOf(keys[i]) === side)
            end = keys[i + 1].t
    return end
}

// The values of the properties a timeline has keyframes for, at time t
function evaluate(name, t, held) {
    const rows = anim[name]
    const out = {}
    for (const key in rows) {
        if (key === "glide")
            continue
        if (key === "lift") {
            const sides = liftSides(rows.lift, t, held ?? {})
            out.liftNear = sides.near
            out.liftFar = sides.far
        } else {
            out[key] = rowValue(rows[key], t)
        }
    }
    return out
}

// When a timeline's last keyframe is (the glide not counted)
function durationOf(name) {
    let end = 1
    for (const key in anim[name])
        if (key !== "glide")
            for (const kf of anim[name][key])
                end = Math.max(end, kf.t)
    return end
}

// Every property at time t of a timeline: from the timeline where it has keyframes, plus what's left of the
// difference it started from (diff), fading out over the timeline; else what it had when it started (held)
function lookOf(name, t, held, diff, duration) {
    const p = evaluate(name, t, held)
    const fade = Math.max(0, 1 - t / Math.max(1, duration))
    const out = {}
    for (const key in identity) {
        if (key in p)
            out[key] = p[key] + (diff[key] ?? 0) * fade
        else
            out[key] = key in held ? held[key] : identity[key]
    }
    return out
}

// Lying flat: where letGo ends
function restLook() {
    return lookOf("letGo", durationOf("letGo"), {}, {}, 1)
}

// How far into its snapped place a component is, p of the way through the glide, and how long the glide takes (ms)
const glideDuration = Math.max(1, anim.snap.glide[anim.snap.glide.length - 1].t)
function glideAt(p) {
    return rowValue(anim.snap.glide, p * glideDuration)
}
