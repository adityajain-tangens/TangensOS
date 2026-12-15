.pragma library

// How a component moves as it's pressed, snapped to another one and let go (ComponentFrame.qml plays it), and how it
// snaps (SnapManager.qml), as designed in the snapping tool (SnappingTool.qml, started with --snapping-tool). The tool
// starts from what's here, and its "Save to app" button writes it back between the snapping-tool lines below.
// Rebuild for the app to use it.
//
// Four timelines: press, snap (dragged up against another component), letGo, and letGoSnapped. Each has steps, and
// each step rows of keyframes, one row per property; the steps' values add up. A keyframe: when (ms), its value, and
// the curve to the next one ([x1, y1, x2, y2], as in CSS's cubic-bezier()).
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
// The app only plays Lift, shadow and glow rows: the tool's position, scale, rotation and alpha rows are left out.
// snapDistance and snapRelease are on screen, in px: how near an edge has to come to snap, and how far it's dragged
// away to let go of it again. snapGap is the space kept between components (WorkspaceModel), at full size, in px.

// snapping-tool: begin
const snapDistance = 30
const snapRelease = 30
const snapGap = 12
const anim = {
    "press": { "sections": [
        { "name": "Lift", "color": "#2f6fde", "rows": {
            "lift": [{"t":30,"v":0,"c":[0.43,0,0.58,1],"a":"far"},{"t":120,"v":80,"c":[0.44,0,0.56,1],"a":"near"},{"t":194,"v":100,"c":[0.4,0,0.58,1],"a":"near"},{"t":240,"v":80,"c":[0.25,0.1,0.25,1],"a":"far"}],
            "shadowBlur": [{"t":30,"v":0,"c":[0.25,0.1,0.25,1]},{"t":240,"v":100,"c":[0.25,0.1,0.25,1]}],
            "shadowAlpha": [{"t":30,"v":0,"c":[0.25,0.1,0.25,1]},{"t":240,"v":0.25,"c":[0.25,0.1,0.25,1]}],
            "glowBlur": [{"t":0,"v":26,"c":[0.25,0.1,0.25,1]}],
            "glowAlpha": [{"t":30,"v":1,"c":[0.25,0.1,0.25,1]},{"t":240,"v":0,"c":[0.25,0.1,0.25,1]}]
        } }
    ] },
    "snap": { "sections": [
        { "name": "Side down", "color": "#8a4fd6", "rows": {
            "glide": [{"t":0,"v":0,"c":[0.2,0.8,0.3,1]},{"t":100,"v":1,"c":[0.25,0.1,0.25,1]}],
            "lift": [{"t":0,"v":80,"c":[0.2,0.8,0.3,1],"a":"far"},{"t":100,"v":0,"c":[0.25,0.1,0.25,1]}],
            "glowX": [{"t":0,"v":0,"c":[0.25,0.1,0.25,1]},{"t":100,"v":12,"c":[0.25,0.1,0.25,1]}],
            "glowBlur": [{"t":0,"v":20,"c":[0.25,0.1,0.25,1]},{"t":100,"v":20,"c":[0.25,0.1,0.25,1]}],
            "glowSpread": [{"t":0,"v":0,"c":[0.25,0.1,0.25,1]},{"t":100,"v":1,"c":[0.25,0.1,0.25,1]}],
            "glowAlpha": [{"t":0,"v":0,"c":[0.25,0.1,0.25,1]},{"t":100,"v":0.7,"c":[0.25,0.1,0.25,1]}],
            "shadowAlpha": [{"t":0,"v":0.25,"c":[0.25,0.1,0.25,1]},{"t":100,"v":0,"c":[0.25,0.1,0.25,1]}]
        } }
    ] },
    "letGo": { "sections": [
        { "name": "Lift", "color": "#2f6fde", "rows": {
            "lift": [{"t":0,"v":80,"c":[0.4,0,0.53,1],"a":"near"},{"t":120,"v":0,"c":[0.4,0,0.57,1],"a":"far"},{"t":200,"v":0,"c":[0.25,0.1,0.25,1]}],
            "shadowY": [{"t":0,"v":14,"c":[0.25,0.1,0.25,1]},{"t":200,"v":0,"c":[0.25,0.1,0.25,1]}],
            "shadowBlur": [{"t":0,"v":26,"c":[0.25,0.1,0.25,1]},{"t":200,"v":0,"c":[0.25,0.1,0.25,1]}],
            "shadowAlpha": [{"t":0,"v":0.35,"c":[0.25,0.1,0.25,1]},{"t":200,"v":0,"c":[0.25,0.1,0.25,1]}],
            "glowBlur": [{"t":0,"v":26,"c":[0.25,0.1,0.25,1]}],
            "glowAlpha": [{"t":0,"v":0,"c":[0.25,0.1,0.25,1]},{"t":200,"v":1,"c":[0.25,0.1,0.25,1]}]
        } }
    ] },
    "letGoSnapped": { "sections": [
        { "name": "Side down", "color": "#8a4fd6", "rows": {
            "lift": [{"t":0,"v":80,"c":[0.4,0,0.2,1],"a":"near"},{"t":180,"v":0,"c":[0.25,0.1,0.25,1]}],
            "shadowAlpha": [{"t":0,"v":0,"c":[0.25,0.1,0.25,1]}],
            "glowX": [{"t":0,"v":12,"c":[0.4,0,0.2,1]},{"t":180,"v":0,"c":[0.25,0.1,0.25,1]}],
            "glowBlur": [{"t":0,"v":30,"c":[0.4,0,0.2,1]},{"t":180,"v":26,"c":[0.25,0.1,0.25,1]}],
            "glowSpread": [{"t":0,"v":6,"c":[0.4,0,0.2,1]},{"t":180,"v":0,"c":[0.25,0.1,0.25,1]}],
            "glowAlpha": [{"t":0,"v":1,"c":[0.25,0.1,0.25,1]}]
        } }
    ] }
}
// snapping-tool: end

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
            return a.v + (b.v - a.v) * lineAt(a, b, t)
    }
    return keys[keys.length - 1].v
}

// How far along the line from keyframe a to keyframe b it is at time t: 0 at a, 1 at b. By a's curve, or, when a has
// a spring (s), by that: it can go past 1 and come back, and it's 1 at b whether or not it has settled by then.
function lineAt(a, b, t) {
    if (t >= b.t)
        return 1
    if (a.s)
        return springAt(a.s, t - a.t)
    return ease(a.c, (t - a.t) / Math.max(0.001, b.t - a.t))
}

// A spring line's default: it goes about a tenth past and settles in about 0.7 s
const defaultSpring = { "stiffness": 300, "damping": 20, "mass": 1, "velocity": 0 }

// How far a spring has got, ms into its line: from 0 toward 1, as a weight (mass) on a spring this stiff, slowed by
// this much damping, starting at this velocity (the whole way per second; more than 0 is toward 1)
function springAt(s, ms) {
    const k = Math.max(0.01, s.stiffness), c = Math.max(0, s.damping), m = Math.max(0.01, s.mass)
    const v = s.velocity ?? 0, t = Math.max(0, ms) / 1000
    const w = Math.sqrt(k / m), z = c / (2 * Math.sqrt(k * m))
    // How far it still is from 1: -1 at the start
    let y
    if (z < 1) {
        const wd = w * Math.sqrt(1 - z * z)
        y = Math.exp(-z * w * t) * (-Math.cos(wd * t) + (v - z * w) / wd * Math.sin(wd * t))
    } else if (z === 1) {
        y = Math.exp(-w * t) * (-1 + (v - w) * t)
    } else {
        const r1 = -w * (z - Math.sqrt(z * z - 1)), r2 = -w * (z + Math.sqrt(z * z - 1))
        const c2 = (v + r1) / (r2 - r1)
        y = (-1 - c2) * Math.exp(r1 * t) + c2 * Math.exp(r2 * t)
    }
    return 1 + y
}

// When a spring has settled (ms): from then on it stays within a thousandth of 1
function springSettles(s) {
    let last = 0
    for (let ms = 0; ms <= 10000; ms += 2)
        if (Math.abs(springAt(s, ms) - 1) >= 0.001)
            last = ms
    return last + 2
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
        sides[side] = t >= b.t ? b.v : from + (b.v - from) * lineAt(a, b, t)
    }
    return sides
}

// When on press each side starts lifting (ms): the start of the first line that moves it. A group's neighbour
// starts lifting as the side facing it does, so they lift together (SnapManager.qml).
function pressSideStart(side) {
    let start = Infinity
    for (const section of anim.press.sections) {
        const keys = section.rows.lift ?? []
        for (let i = 0; i < keys.length - 1; i++)
            if (liftSideOf(keys[i]) === side)
                start = Math.min(start, keys[i].t)
    }
    return start === Infinity ? 0 : start
}

// The values of the properties a timeline has keyframes for, at time t, its steps added up
function evaluate(name, t, held) {
    const out = {}
    const add = (key, v) => out[key] = (out[key] ?? 0) + v
    for (const section of anim[name].sections)
        for (const key in section.rows) {
            if (!(key in identity) && key !== "lift")
                continue
            const keys = section.rows[key]
            if (key === "lift") {
                const sides = liftSides(keys, t, held ?? {})
                add("liftNear", sides.near)
                add("liftFar", sides.far)
            } else {
                add(key, rowValue(keys, t))
            }
        }
    return out
}

// When a timeline's last keyframe is
function durationOf(name) {
    let end = 1
    for (const section of anim[name].sections)
        for (const key in section.rows)
            for (const kf of section.rows[key])
                end = Math.max(end, kf.t)
    return end
}

// Every property at time t of a timeline: from the timeline where it has keyframes, plus what's left of the
// difference it started from (diff), fading out over the timeline; else what it had when it started (held)
function lookOf(name, t, held, diff, duration) {
    const p = evaluate(name, t, held)
    const fade = Math.max(0, 1 - t / Math.max(1, duration))
    const out = {}
    // Let go ends lying flat, so what it has no row for fades back to how it is at rest (a snapped glow's offset)
    const toRest = name === "letGo" || name === "letGoSnapped"
    for (const key in identity) {
        const from = key in held ? held[key] : identity[key]
        if (key in p)
            out[key] = p[key] + (diff[key] ?? 0) * fade
        else
            out[key] = toRest ? identity[key] + (from - identity[key]) * fade : from
    }
    return out
}

// Lying flat: where letGo ends
function restLook() {
    return lookOf("letGo", durationOf("letGo"), {}, {}, 1)
}

// How far into its snapped place a component is, p of the way through the glide (Snap's Glide row), and how long
// the glide takes (ms)
const glideKeys = anim.snap.sections[0].rows.glide ?? []
const glideDuration = glideKeys.length > 1 ? Math.max(1, glideKeys[glideKeys.length - 1].t) : 150
function glideAt(p) {
    return glideKeys.length > 0 ? rowValue(glideKeys, p * glideDuration) : p
}
