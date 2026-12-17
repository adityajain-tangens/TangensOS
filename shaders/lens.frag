#version 440

// The lens's glass (LensItem.qml), drawn pixel by pixel. Like the prototype's (lens/glass.js), the small ball once it's
// all glass: what's seen in it (map) as through a crystal ball. The middle enlarged, the rest gathered smaller and
// smaller toward the rim, where it turns over; colours part a little there. The large sphere bends it as a globe
// instead: true to size in the middle, curving away only toward the rim (globe()); there what it looks at is also seen
// sharp and live, from a second pair of pictures of just that part (seenAt()). The component under the pointer there
// has a strong glow round it, drawn here; one being carried out of it has its place greyed. Lit by one light at the top left, like
// every space and button in the prototype: a shadow cast away from it, a clear rim, a glint and the light it gathers.
// The room around the ball in the item is for its shadow.

// Where this pixel is in the item: (0, 0) at the top left, (1, 1) at the bottom right
layout(location = 0) in vec2 qt_TexCoord0;
// Its colour, premultiplied by its opacity, as Qt Quick expects
layout(location = 0) out vec4 fragColor;

// The values LensItem.qml gives it: Qt's own two first, then each property of the ShaderEffect with the same name
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The ball's radius, in pixels
    float radius;
    // The item's size, in pixels: the ball and the room around it
    vec2 itemSize;
    // Where on the workspace the picture is, at full size: x, y, width, height
    vec4 mapRect;
    // Where the ball looks, on the workspace at full size: the spot at its middle, and how far from it its rim would
    // reach with no bending
    vec2 viewCenter;
    float viewRadius;
    // The workspace's background, seen past the picture's edges
    vec4 ground;
    // 1 while the pointer is on it, 0 when it isn't; below 0 while it's pressed. It bends a little differently then.
    float hover;
    // How lit it is: its shadow, rim, glint and the light it gathers. 1: all of it. (Later it fades in as it arrives.)
    float lit;
    // How much it bends like the large sphere: 0 the small ball (a crystal ball), 1 the large sphere (a globe).
    // It slides between them as the ball grows and shrinks.
    float big;
    // Where on the workspace the sharp pictures are, at full size: x, y, width, height. Only the part the large sphere
    // is looking at (LensItem.qml sharpArea).
    vec4 sharpRect;
    // How much the sharp pictures are used: 0 not at all (the small ball has none), 1 fully (the large sphere). It slides
    // between them as the ball grows and shrinks.
    float sharpOn;
    // The component under the pointer in the large sphere (LensItem.qml hoveredFrame), for its glow: where it is on the
    // workspace (x, y, width, height), its corners' radius, and its glow's colour (its group's), in workspace pixels
    vec4 hoveredRect;
    float hoveredCorner;
    vec4 hoveredColor;
    // How much its glow is seen: 0 none (nothing under the pointer), 1 all of it. Eased by LensItem.qml.
    float hoveredGlow;
    // The component being carried out of the large sphere (LensItem.qml carried), for its place there to be greyed:
    // where it is on the workspace, its corners' radius, and how grey (0 not at all, 1 fully; eased by LensItem.qml)
    vec4 carriedRect;
    float carriedCorner;
    float carriedGrey;
};

// What's seen in the glass, as a picture (LensItem.qml map): the workspace
layout(binding = 1) uniform sampler2D map;
// The maximized components in their places on it, the same part of the workspace (LensItem.qml standIns): laid over it
layout(binding = 2) uniform sampler2D standIns;
// The same two again, live and as sharp as the screen, but only of the part the large sphere is looking at (sharpRect).
// Used over the coarse ones wherever they reach (seenAt()).
layout(binding = 3) uniform sampler2D sharpMap;
layout(binding = 4) uniform sampler2D sharpStandIns;

// The picture at this spot (0..1 each way), or nothing past its edges.
// It's always read, then dropped when outside, rather than read only inside: the graphics card picks how smooth to
// read it by comparing neighbouring pixels, and that only works when every pixel reads it.
vec4 pictureAt(vec2 spot) {
    // The maximized components over the workspace. Both pictures are premultiplied (colour scaled by how opaque it is).
    vec4 over = texture(standIns, spot);
    vec4 c = over + texture(map, spot) * (1.0 - over.a);
    vec2 within = step(vec2(0.0), spot) * step(spot, vec2(1.0));
    return c * within.x * within.y;
}

// How far a point is from the edge of a rounded rectangle this size (half its width and height) round (0, 0), with
// corners this round: below 0 inside it, 0 on its edge, above 0 outside it
float roundedBoxDistance(vec2 p, vec2 halfSize, float r) {
    vec2 q = abs(p) - halfSize + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// A different tiny number for each screen pixel, 0..1: noise that hides steps in smooth shades
float noise(vec2 at) {
    return fract(sin(dot(at, vec2(12.9898, 78.233))) * 43758.5453);
}

// The large sphere's bend, like the prototype's (lens/glass.js globe()): the workspace as if printed on a globe seen
// from the front. A point this share of the radius from the middle (r) shows what lies asin(r) round the globe, so it
// reaches this many times as far as it would with no bending: hardly more in the middle (true to size there), more
// and more toward the rim, where the globe's horizon is. LensMath.js globe() is the same, for the pointer.
float globe(float r) {
    r = min(r, 0.9995);
    return r < 1e-3 ? 1.0 : asin(r) / r;
}

// The maximized components over the workspace, from the sharp pictures, at this spot in them (0..1 each way)
vec4 sharpAt(vec2 spot) {
    vec4 over = texture(sharpStandIns, spot);
    return over + texture(sharpMap, spot) * (1.0 - over.a);
}

// What's seen at a point on the workspace this far from where the ball looks: from the sharp pictures where they
// reach, fading over to the coarse ones across a thin band just inside their edge (3% of their width or height), and
// from the coarse ones past them, or while there are no sharp ones (sharpOn 0).
// Both are always read, then weighed, rather than one or the other, for the same reason as in pictureAt().
vec4 seenAt(vec2 offset) {
    vec2 onWorkspace = viewCenter + offset;
    vec4 coarse = pictureAt((onWorkspace - mapRect.xy) / mapRect.zw);
    vec2 sharpSpot = (onWorkspace - sharpRect.xy) / max(sharpRect.zw, vec2(1e-3));
    vec4 sharp = sharpAt(sharpSpot);
    // How far inside the sharp pictures' edge this is, as a share of them: below 0 outside them
    vec2 fromEdge = min(sharpSpot, 1.0 - sharpSpot);
    float sharpShare = smoothstep(0.0, 0.03, min(fromEdge.x, fromEdge.y)) * sharpOn;
    return mix(coarse, sharp, sharpShare);
}

void main() {
    // This pixel's place from the ball's middle, in pixels, and how far inside its edge it is (below 0: outside)
    vec2 p = (qt_TexCoord0 - 0.5) * itemSize;
    float inside = radius - length(p);
    // A smooth edge one screen pixel wide, however the screen is scaled: fwidth() is how much `inside` changes
    // from one screen pixel to the next
    float edge = clamp(inside / max(fwidth(inside), 1e-4) + 0.5, 0.0, 1.0);

    // Its shadow on what's behind it, cast away from the light (down and to the right). The small ball's is dark where the
    // ball meets it, fading out within a few pixels; the large sphere's is cast farther, wide and soft, so it floats over
    // everything. It slides between them as the ball grows (big). The prototype's numbers.
    float awayFromBall = length(p - vec2(3.4, 4.4) * (1.0 + 9.0 * big)) - radius;
    float shadow = mix(0.3, 0.26, big) * smoothstep(6.5 + 46.0 * big, -4.5 - 6.0 * big, awayFromBall) * lit;
    vec3 shadowColor = vec3(0.05, 0.07, 0.1);
    // Well outside the ball: only its shadow
    if (inside < -0.75) {
        fragColor = vec4(shadowColor, 1.0) * shadow * qt_Opacity;
        return;
    }

    // How far from the middle, 0 there and 1 at the rim, and the ball's height there
    float r = length(p) / radius;
    float rr = min(1.0, r * r), z = sqrt(max(0.0, 1.0 - rr));
    // As through a ball: each pixel reaches this many times as far as it would with no bending. Under 1 in the middle,
    // so the middle is enlarged; rising steeply toward the rim, so the rest is gathered there. The prototype's numbers.
    // On it, the middle is enlarged more and the rim gathers more; pressed, less of both.
    float ball = mix(0.8, 0.54, hover) + mix(0.62, 1.02, hover) * rr / (z + 0.13);
    // At the very rim (its outer 5%) it turns over, like a real glass ball's edge. The large sphere doesn't.
    float turnOver = smoothstep(0.95, 1.0, r) * 0.75 * (1.0 - big);
    // How far each pixel reaches, as through the small crystal ball, and as on the large sphere's globe; mixed by `big`
    float bend = mix(ball * (1.0 - 1.55 * turnOver), globe(r), big);
    // How far from where the ball looks, on the workspace, this pixel shows
    vec2 reachOut = (p / radius) * viewRadius * bend;

    // Colours part at the rim: red is read a little farther out, blue a little farther in, green where it is.
    // Hardly at all in the middle, a few pixels at the rim. On the large sphere only a twentieth as much, so it parts
    // by about as few pixels as on the small ball.
    float split = (0.004 + 0.022 * pow(r, 5.0)) * mix(1.0, 0.05, big);
    vec4 g = seenAt(reachOut);
    vec4 red = seenAt(reachOut * (1.0 + split));
    vec4 blue = seenAt(reachOut * (1.0 - split));
    // Each colour over the background, as the picture is premultiplied (its colour already scaled by how opaque it is)
    vec3 col = vec3(ground.r * (1.0 - red.a) + red.r,
                    ground.g * (1.0 - g.a) + g.g,
                    ground.b * (1.0 - blue.a) + blue.b);

    // The component under the pointer, on the large sphere: its glow in its group's colour, like the prototype's
    // (lens/glass.js, round 56). A halo round it: almost solid colour at its edge, mostly gone 10 screen pixels out,
    // all of it within about 20, however far in or out the sphere is zoomed; and the component itself a touch
    // brighter. Worked out at the spot on the workspace this pixel shows, so it bends with everything, to the rim.
    // A glow with hardly any colour (white) is stronger and nearly white, as on the workspace (glow.frag).
    float hoverShown = hoveredGlow * big;
    if (hoverShown > 0.0) {
        vec2 onWorkspace = viewCenter + reachOut;
        // How many workspace pixels one screen pixel shows here, to measure the glow in screen pixels
        float perPixel = max(1e-5, 0.5 * (length(dFdx(onWorkspace)) + length(dFdy(onWorkspace))));
        vec2 halfSize = hoveredRect.zw * 0.5;
        float fromEdge = roundedBoxDistance(onWorkspace - hoveredRect.xy - halfSize, halfSize,
                                            min(hoveredCorner, min(halfSize.x, halfSize.y))) / perPixel;
        float out0 = max(fromEdge, 0.0);
        // Only outside its edge: a bright part right at it, and a tail
        float halo = (exp(-out0 * out0 / 40.0) * 0.5 + exp(-out0 / 9.0) * 0.42) * step(0.0, fromEdge) * hoverShown;
        float pale = 1.0 - smoothstep(0.05, 0.22, max(hoveredColor.r, max(hoveredColor.g, hoveredColor.b))
                                                  - min(hoveredColor.r, min(hoveredColor.g, hoveredColor.b)));
        vec3 glowColor = mix(hoveredColor.rgb, vec3(1.0), pale * 0.9);
        col = mix(col, glowColor, clamp(halo * (1.0 + 1.8 * pale), 0.0, 0.95));
        // ... and the component itself a touch brighter (4%)
        col = mix(col, vec3(1.0), 0.04 * smoothstep(0.5, -0.5, fromEdge) * hoverShown);
    }

    // The component being carried out of it: its place greyed, a light cool grey over it, like the prototype's
    // (lens/glass.js, round 56), bent with everything. Its edge smooth over about a screen pixel.
    float greyShown = carriedGrey * big;
    if (greyShown > 0.0) {
        vec2 onWorkspace = viewCenter + reachOut;
        float perPixel = max(1e-5, 0.5 * (length(dFdx(onWorkspace)) + length(dFdy(onWorkspace))));
        vec2 halfSize = carriedRect.zw * 0.5;
        float fromEdge = roundedBoxDistance(onWorkspace - carriedRect.xy - halfSize, halfSize,
                                            min(carriedCorner, min(halfSize.x, halfSize.y))) / perPixel;
        col = mix(col, vec3(0.784, 0.808, 0.839), 0.62 * greyShown * smoothstep(0.6, -0.6, fromEdge));
    }

    // The light, from the top left. N: which way the ball's surface faces here (out from its middle); facing: how much
    // that is toward the light (1), or away from it (-1). Then the prototype's light, in its order.
    // The large sphere keeps its light at its rim, so what's in it is clear and bright nearly all the way out: how far out
    // each pixel counts as being (rimward) stays low until close to the rim. It slides there as the ball grows (big).
    float rimward = mix(r, pow(min(r, 1.0), 5.0), big);
    vec2 N = p / max(length(p), 1e-4);
    vec2 L = normalize(vec2(-0.55, -0.83));
    float facing = dot(N, L), near = max(facing, 0.0), far = max(-facing, 0.0);
    // What its rim reflects: the room around it, soft, a little brighter on the side toward the light
    vec3 sky = vec3(0.5, 0.54, 0.6) + 0.12 * facing;
    // How much it reflects: more and more toward the rim, where it's seen at a glancing angle
    float reflects = pow(1.0 - sqrt(max(0.0, 1.0 - rimward * rimward)), 2.2);
    // Through clear glass: a breath of cool tint, fainter on the large sphere, darker toward the rim
    vec3 tint = mix(vec3(0.925, 0.94, 0.96), vec3(0.97, 0.975, 0.985), big);
    vec3 lightCol = col * tint * (1.0 - vec3(0.34, 0.3, 0.25) * pow(rimward, 4.0));
    // Its body is thicker away from the light: a little shade there near the rim, never on the rim itself
    lightCol *= 1.0 - 0.16 * smoothstep(0.45, 0.92, rimward) * smoothstep(0.4, -1.0, facing);
    // The rim clears: it carries the light round, more on the lit side
    lightCol = mix(lightCol, sky * 1.12, reflects * mix(0.42, 0.62, near));
    // The caustic: the light it has gathered, a soft crescent just inside the rim, opposite the light
    lightCol += (sky * 0.7 + 0.06) * 0.55 * exp(-pow((rimward - 0.87) / 0.1, 2.0)) * pow(far, 2.0);
    // The glint, right on the rim toward the light: a thin bright line about 1.7 pixels in; on the large sphere about 3.7
    // pixels in, and three times as wide
    float depth = max(inside, 0.0);
    lightCol += vec3(1.0, 0.995, 0.98) * 0.85 * exp(-pow((depth - 1.7 - 2.0 * big) / (1.25 + 2.5 * big), 2.0)) * pow(near, 1.7);
    // ... its fainter answer all round, strongest on the far side
    lightCol += vec3(1.0) * 0.34 * exp(-pow((depth - 1.5) / 1.1, 2.0)) * (0.22 + pow(far, 2.5));
    // ... and a soft highlight a few pixels in, toward the light; on the large sphere a wide sheen about 25 pixels in
    lightCol += vec3(1.0) * 0.16 * exp(-pow((depth - 5.5 - 20.0 * big) / (3.2 + 16.0 * big), 2.0)) * pow(near, 2.2);
    col = mix(col, lightCol, lit);
    // Half a shade of noise either way, so the smooth shades show no steps
    col += (noise(gl_FragCoord.xy) - 0.5) / 255.0;

    // The ball inside its edge, its shadow outside it
    float shadowLeft = shadow * (1.0 - edge);
    fragColor = vec4(clamp(col, 0.0, 1.0) * edge + shadowColor * shadowLeft, edge + shadowLeft) * qt_Opacity;
}
