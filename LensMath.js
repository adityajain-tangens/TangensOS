// The lens's geometry (LensItem.qml): plain functions, numbers in and numbers out, nothing kept between calls.
// Positions on the workspace are at full size (like WorkspaceModel's areas); positions in the window are in pixels.
//
// The large sphere looks through a camera: the spot on the workspace at the sphere's middle (center), and how many
// window pixels one workspace pixel takes there (scale). The shader's viewCenter is that spot, and its viewRadius is the
// sphere's radius divided by the scale. The sphere bends what's farther from its middle like a globe (globe(), the same
// as shaders/lens.frag's). Fitting what it opens on (fitCamera) leaves the bend out, as it's true to size in the middle;
// finding what's under the pointer (toWorkspace) takes it in, so it's right out to the rim.

// How many times as far as with no bending a point this share of the radius from the large sphere's middle reaches:
// the workspace as if printed on a globe seen from the front. The same as shaders/lens.frag globe().
function globe(r) {
    r = Math.min(r, 0.9995)
    return r < 1e-3 ? 1 : Math.asin(r) / r
}

// From 0 to 1, starting and ending softly, for `x` from 0 to 1 (held at 0 before that, and at 1 after)
function smooth(x) {
    x = Math.min(1, Math.max(0, x))
    return x * x * x * (x * (x * 6 - 15) + 10)
}

// The value this share of the way from `a` to `b`
function mix(a, b, share) {
    return a + (b - a) * share
}
function mixPoints(a, b, share) {
    return Qt.point(mix(a.x, b.x, share), mix(a.y, b.y, share))
}

// The same for sizes and zooms: even to the eye, as each equal step of the share multiplies it by the same amount
function mixSizes(a, b, share) {
    return Math.exp(mix(Math.log(a), Math.log(b), share))
}

// The glass grown this far: 0 the small ball, 1 the large sphere, anything between on the way from one to the other.
// Its middle and radius; how much it bends like the large sphere (`big`, the shader's), which is all the large sphere's
// way once its radius is 55% of the way there; and how much everything behind it steps back (`veil`, shaders/veil.frag),
// fully once its radius is 70% of the way there. Like the prototype's (lens/lens.js bigU, veilK).
function sphereAt(grown, smallCenter, smallRadius, bigCenter, bigRadius) {
    const radius = mixSizes(smallRadius, bigRadius, grown)
    const share = (radius - smallRadius) / (bigRadius - smallRadius)
    return {
        center: mixPoints(smallCenter, bigCenter, grown),
        radius: radius,
        big: smooth(share / 0.55),
        veil: smooth(share / 0.7)
    }
}

// Where the glass looks when it's grown this far (`sphere` is sphereAt()'s): the spot on the workspace at its middle, how
// far from it its rim would reach with no bending (the shader's viewCenter and viewRadius), and how many window pixels a
// workspace pixel takes at its middle, so it can be used as a camera. Small, it looks at smallViewCenter, reaching
// smallViewRadius; large, through the large sphere's camera. Like the prototype's (lens/lens.js camMix(), kc): one
// camera goes from the one to the other along with the growth, its middle moving as its zoom does; early on, while the
// glass still bends like the small ball, it mostly still sees as the small ball does.
function viewAt(grown, sphere, smallRadius, smallViewCenter, smallViewRadius, camera) {
    const smallScale = smallRadius / smallViewRadius
    const scale = mixSizes(smallScale, camera.scale, grown)
    // How far its middle has moved: as far as the zoom has come (as far as it has grown, if both zooms are the same)
    const zooming = camera.scale / smallScale - 1
    const moved = Math.abs(zooming) > 1e-6 ? (scale / smallScale - 1) / zooming : grown
    const radius = mix(smallViewRadius, sphere.radius / scale, sphere.big)
    return {
        center: mixPoints(smallViewCenter, mixPoints(smallViewCenter, camera.center, moved), sphere.big),
        radius: radius,
        scale: sphere.radius / radius
    }
}

// The smallest rectangle holding both, like Workspace.qml unite()
function unite(a, b) {
    const left = Math.min(a.x, b.x), top = Math.min(a.y, b.y)
    return Qt.rect(left, top, Math.max(a.x + a.width, b.x + b.width) - left, Math.max(a.y + a.height, b.y + b.height) - top)
}

// A rectangle with this much more room on every side
function grow(r, by) {
    return Qt.rect(r.x - by, r.y - by, r.width + 2 * by, r.height + 2 * by)
}

// The rectangle this share of the way from `a` to `b`: 0 is `a`, 1 is `b`
function between(a, b, share) {
    return Qt.rect(mix(a.x, b.x, share), mix(a.y, b.y, share), mix(a.width, b.width, share), mix(a.height, b.height, share))
}

// How far a point is from a rectangle: 0 inside it
function distance(r, p) {
    return Math.hypot(Math.max(r.x - p.x, 0, p.x - (r.x + r.width)), Math.max(r.y - p.y, 0, p.y - (r.y + r.height)))
}

// The clearest part of the large sphere, in the window: around its middle, mostly up and to the right of it, where it's
// least bent, and inside the window with 16 pixels to spare (the prototype's BIG.SEE)
function seeBox(center, radius, windowWidth, windowHeight) {
    const left = Math.max(16, center.x - 0.7 * radius), right = Math.min(windowWidth - 16, center.x + 0.78 * radius)
    const top = Math.max(16, center.y - 0.8 * radius), bottom = Math.min(windowHeight - 16, center.y + 0.16 * radius)
    return Qt.rect(left, top, right - left, bottom - top)
}

// The camera that shows this area of the workspace as large as fits in `box` (the clearest part), its middle on the
// box's middle, at most `maxScale` times full size
function fitCamera(area, box, sphereCenter, maxScale) {
    const scale = Math.min(box.width / Math.max(1, area.width), box.height / Math.max(1, area.height), maxScale)
    return {
        center: Qt.point(area.x + area.width / 2 - (box.x + box.width / 2 - sphereCenter.x) / scale,
                         area.y + area.height / 2 - (box.y + box.height / 2 - sphereCenter.y) / scale),
        scale: scale
    }
}

// The spot on the workspace under a point in the window, through this camera, as the large sphere bends it
function toWorkspace(windowPoint, sphereCenter, sphereRadius, camera) {
    const dx = windowPoint.x - sphereCenter.x, dy = windowPoint.y - sphereCenter.y
    const reach = globe(Math.hypot(dx, dy) / sphereRadius) / camera.scale
    return Qt.point(camera.center.x + dx * reach, camera.center.y + dy * reach)
}

// The part of the workspace, at full size, the large sphere shows sharp: what it sees through the part of it that's in
// the window, out to `inner` of its radius (past that it's squeezed so small that the coarse picture is enough), and
// on the workspace's picture (`within`, LensItem's mapArea). A box in the window round that part of the sphere, seen
// through the camera; made as much larger as the globe bends at `inner` (globe()), so it holds all that's seen in it.
// Empty (no width or height) when none of it is in the window or on the picture.
function sharpArea(sphereCenter, sphereRadius, camera, windowWidth, windowHeight, within, inner) {
    const reach = inner * sphereRadius
    const left = Math.max(0, sphereCenter.x - reach), right = Math.min(windowWidth, sphereCenter.x + reach)
    const top = Math.max(0, sphereCenter.y - reach), bottom = Math.min(windowHeight, sphereCenter.y + reach)
    const k = globe(inner) / camera.scale
    const box = Qt.rect(camera.center.x + (left - sphereCenter.x) * k, camera.center.y + (top - sphereCenter.y) * k,
                        Math.max(0, right - left) * k, Math.max(0, bottom - top) * k)
    // Only what's on the picture too
    const x0 = Math.max(box.x, within.x), y0 = Math.max(box.y, within.y)
    const x1 = Math.min(box.x + box.width, within.x + within.width), y1 = Math.min(box.y + box.height, within.y + within.height)
    return Qt.rect(x0, y0, Math.max(0, x1 - x0), Math.max(0, y1 - y0))
}

// The ladder of zoom levels around the spot p on the workspace, farthest first, each a camera:
//   1. the whole workspace (`whole`);
//   2. the group under p, or the nearest one to it, with 40 pixels around it, as the sphere opens on;
//   3. its component under p, or the nearest one, with a little of the group around it: the rectangle
//      `focusShare` of the way from the component to its group (0.3: mostly the component, its neighbours peeking in).
// `groups` is a list of groups, each a list of its components' areas. A level that isn't at least 18% closer than the one
// before is left out, like the workspace's zoom stops: a component on its own has no third level.
function ladder(p, groups, whole, box, sphereCenter, focusShare) {
    const cameras = [fitCamera(whole, box, sphereCenter, 1.2)]
    const add = (camera) => { if (camera.scale >= cameras[cameras.length - 1].scale * 1.18) cameras.push(camera) }
    let group = null, groupArea = null
    for (const members of groups) {
        const area = members.reduce(unite)
        if (groupArea === null || distance(area, p) < distance(groupArea, p)) {
            group = members
            groupArea = area
        }
    }
    if (group === null)
        return cameras
    const around = grow(groupArea, 40)
    add(fitCamera(around, box, sphereCenter, 1.2))
    const member = group.reduce((a, b) => distance(b, p) < distance(a, p) ? b : a)
    add(fitCamera(between(member, around, focusShare), box, sphereCenter, 2.5))
    return cameras
}
