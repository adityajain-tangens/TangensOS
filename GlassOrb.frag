#version 440

// Draws the glass orb of GlassButton.qml: the button's content, seen through a ball of glass.
// Given a tab size, it's instead a rectangle with a tab on top at the left, like ExpandedNavigationContainerItem's.
// The middle is magnified, the rim stretches and bends it outward (or shows it flipped, edgeMirror), and the
// colours split slightly near the edge.
// Wherever the bending looks past the content, it shows what's behind the button, bent the same way (behind), or is
// see-through when it isn't given that.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 orbSize;           // width and height of the orb, in pixels; a pill shape when they differ
    vec2 contentOrigin;     // top-left of the content, in pixels from the orb's top-left
    vec2 contentSize;       // in pixels
    float magnification;
    float edgeDistortion;
    float distortionWidth;  // in pixels in from the edge
    float colorFringe;
    float blurAmount;       // in pixels
    vec4 tint;
    float tintOpacity;
    float highlightStrength;
    float highlightSize;    // in pixels
    vec2 highlightPosition; // -1 to 1 across the orb
    float borderWidth;      // in pixels
    vec4 borderColor;
    float borderOpacity;
    float borderSoftness;   // in pixels
    float innerGlow;
    float rimSheen;         // light that comes through the ball and lands inside the rim, opposite the shiny spot
    vec2 tabSize;           // in pixels; 0 wide for the plain rounded orb
    float cornerRadius;     // in pixels, for the tab shape: its corners, and the curve where the tab meets the rest
    vec4 shadowColor;       // the inner shadow: a shadow cast inward from the edge, over the glass
    float shadowOpacity;
    float shadowSize;       // in pixels: how far in it fades out
    vec2 shadowOffset;      // in pixels: which way it's cast, as if the light came from the other side
    // The glints: two short streaks of light just inside the rim, following its curve. Each has a strength, a length
    // along the edge, a width across it and an inset from it, in pixels, and a position for its middle: the left one's
    // from the top-left, the right one's from the top of the right side (the tab's, or the orb's when it's not a tab).
    float leftGlintStrength;
    float leftGlintLength;
    float leftGlintWidth;
    float leftGlintInset;
    vec2 leftGlintPosition;
    float rightGlintStrength;
    float rightGlintLength;
    float rightGlintWidth;
    float rightGlintInset;
    vec2 rightGlintPosition;
    float centerBulge;      // how much the whole orb bends the content like a ball: most magnified in the middle,
                            // less and less toward the rim. 0 is flat, the bending only at the rim.
    float edgeMirror;       // 0 to 1: how much the rim shows a flipped copy of the content just inside it, like the
                            // edge of a thick pane of glass, instead of only stretching it. 0 is off.
    float mirrorWidth;      // in pixels in from the edge: how deep the flipped copy reaches
    float backdropOn;       // 1 when there's a picture of what's behind the button, 0 for see-through
    float backdropMargin;   // in pixels: how far that picture reaches past the orb on every side
    float edgeClear;        // 0 to 1: how much the content clears away toward the edge, across the bending rim, so
                            // what's behind is seen bent there
};

layout(binding = 1) uniform sampler2D source;
layout(binding = 2) uniform sampler2D behind;

// The content at a point given in orb pixels, over what's behind the button; clear outside the content without that.
// `keep` is how much of the content there is: 1 all of it, 0 none.
vec4 content(vec2 orbPixel, float keep)
{
    vec2 uv = (orbPixel - contentOrigin) / contentSize;
    vec4 c = texture(source, uv);
    if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0)
        c = vec4(0.0);
    // Tint the content only
    c.rgb = mix(c.rgb, tint.rgb * c.a, tintOpacity);
    c *= keep;
    vec2 behindUv = (orbPixel + backdropMargin) / (orbSize + 2.0 * backdropMargin);
    return c + texture(behind, clamp(behindUv, 0.0, 1.0)) * backdropOn * (1.0 - c.a);
}

// How far a point is outside a rounded box, in pixels; negative inside
float roundedBox(vec2 point, vec2 topLeft, vec2 size, float radius)
{
    vec2 d = abs(point - topLeft - size * 0.5) - size * 0.5 + radius;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

// How far a point (in pixels from the orb's top-left) is in from the orb's edge; negative outside
float fromEdgeAt(vec2 point)
{
    if (tabSize.x > 0.0) {
        // The tab shape: a tab on a wider body, with an inward curve where the tab's right side meets the body's top,
        // round `middle`. Level with the tab's straight side it's the tab's own edge that's near, past the curve the
        // body's, and in between the curve. So it's the true distance everywhere, with no creases in the bending.
        float c = max(cornerRadius, 0.5);
        vec2 middle = vec2(tabSize.x + c, tabSize.y - c);
        float tab = -roundedBox(point, vec2(0.0), vec2(tabSize.x, orbSize.y), c);
        // Its corner is less round when there's little room for it right of the curve
        float body = -roundedBox(point, vec2(0.0, tabSize.y), vec2(orbSize.x, orbSize.y - tabSize.y),
                                 clamp(orbSize.x - middle.x, 0.5, c));
        if (point.y <= middle.y)
            return point.x >= middle.x ? max(tab, body) : tab;
        if (point.x >= middle.x)
            return body;
        return min(length(point - middle) - c, -roundedBox(point, vec2(0.0), orbSize, c));
    }
    // A rounded rectangle whose corners are as round as they can be: a circle when square
    return -roundedBox(point, vec2(0.0), orbSize, min(orbSize.x, orbSize.y) * 0.5);
}

// Which way is straight in from the nearest edge, at a point (in pixels from the orb's top-left)
vec2 inwardAt(vec2 point)
{
    vec2 g = vec2(fromEdgeAt(point + vec2(1.0, 0.0)) - fromEdgeAt(point - vec2(1.0, 0.0)),
                  fromEdgeAt(point + vec2(0.0, 1.0)) - fromEdgeAt(point - vec2(0.0, 1.0)));
    return length(g) > 1e-4 ? normalize(g) : vec2(0.0);
}

// A glint: a line `inset` in from the edge, so it follows the edge's curve, `width` thick,
// lit for `len` along it around `middle`. Solid, with soft ends and sides.
float glintAt(vec2 point, float fromEdge, vec2 middle, float len, float width, float inset)
{
    float across = 1.0 - smoothstep(width * 0.5, width * 0.5 + 1.0, abs(fromEdge - inset));
    float along = 1.0 - smoothstep(len * 0.25, max(len * 0.5, 0.001), length(point - middle));
    return across * along;
}

vec4 blurred(vec2 orbPixel, float keep)
{
    if (blurAmount <= 0.0)
        return content(orbPixel, keep);
    vec4 sum = content(orbPixel, keep);
    for (int i = 0; i < 8; i++) {
        float a = float(i) * 0.785398;
        sum += content(orbPixel + vec2(cos(a), sin(a)) * blurAmount, keep);
    }
    return sum / 9.0;
}

void main()
{
    vec2 halfSize = orbSize * 0.5;
    vec2 point = qt_TexCoord0 * orbSize;       // pixels from the top-left
    vec2 q = point - halfSize;                 // pixels from the middle
    vec2 p = q / halfSize;                     // -1 to 1 across the orb
    // Pixels in from the edge
    float fromEdge = fromEdgeAt(point);
    // How near the edge it is: 0 deep inside, 1 at the edge. The rim is as deep as the corners are round.
    float radius = tabSize.x > 0.0 ? max(cornerRadius, 0.5) : min(halfSize.x, halfSize.y);
    float r = clamp(1.0 - fromEdge / radius, 0.0, 1.0);

    // How far into the bending rim this point is: 0 inside, 1 at the edge
    // On the tab shape it's never deeper than the corners are round: past that, the ways in from two edges would clash
    float rim = max(tabSize.x > 0.0 ? min(distortionWidth, radius) : distortionWidth, 0.001);
    float e = 1.0 - smoothstep(0.0, rim, fromEdge);
    // Near the rim the glass looks across less of the content, so it seems stretched outward.
    // A negative edgeDistortion does the opposite: the rim squeezes the content inward.
    // The tab shape is a slab with rounded edges rather than a ball: its rim looks straight in from the edge instead
    // (slab, below), the same all the way round, as looking toward the middle would hardly bend something so wide.
    float bend = edgeDistortion * e * e;
    float scale = (tabSize.x > 0.0 ? 1.0 : max(0.02, 1.0 - bend)) / magnification;
    // The bulge: in the middle it looks across less of the content (magnified more), back to no change at the rim,
    // so straight lines through the orb curve
    scale *= 1.0 - centerBulge * (1.0 - r * r);
    float fringe = colorFringe * e;

    // The mirror: within mirrorWidth of the edge, it looks at the content as far in past mirrorWidth as the point
    // is in front of it, so the strip by the edge shows the strip inside it flipped, meeting it at mirrorWidth
    vec2 seen = q;
    if (edgeMirror > 0.0 && mirrorWidth > 0.0 && fromEdge < mirrorWidth)
        seen += inwardAt(point) * edgeMirror * 2.0 * (mirrorWidth - max(fromEdge, 0.0));

    vec2 slab = tabSize.x > 0.0 ? inwardAt(point) * bend * 2.0 * rim : vec2(0.0);
    // How far red and blue are seen to either side of green
    vec2 apart = tabSize.x > 0.0 ? slab * colorFringe : seen * scale * fringe;

    float keep = 1.0 - edgeClear * e;
    vec2 at = halfSize + seen * scale + slab;
    vec4 g = blurred(at, keep);
    float red = blurred(at + apart, keep).r;
    float blue = blurred(at - apart, keep).b;
    vec4 col = vec4(red, g.g, blue, g.a);

    // Light caught inside the rim, and the shiny spot
    float glow = innerGlow * pow(smoothstep(0.6, 1.0, r), 2.0);
    float shine = highlightStrength * (1.0 - smoothstep(0.0, max(highlightSize, 0.001), length(q - highlightPosition * halfSize)));
    // The sheen: a soft crescent just inside the rim, on the side facing away from the shiny spot
    vec2 away = length(highlightPosition) > 0.001 ? -normalize(highlightPosition) : vec2(0.7071);
    float facing = max(dot(normalize(p + 1e-5), away), 0.0);
    float band = smoothstep(0.55, 0.88, r) * (1.0 - 0.6 * smoothstep(0.93, 1.0, r));
    float sheen = rimSheen * band * facing * facing;
    // The glints
    float rightSide = tabSize.x > 0.0 ? tabSize.x : orbSize.x;
    float glint = max(leftGlintStrength * glintAt(point, fromEdge, leftGlintPosition,
                                                  leftGlintLength, leftGlintWidth, leftGlintInset),
                      rightGlintStrength * glintAt(point, fromEdge, vec2(rightSide, 0.0) + rightGlintPosition,
                                                   rightGlintLength, rightGlintWidth, rightGlintInset));
    float light = clamp(glow + shine + sheen + glint, 0.0, 1.0);
    col = col * (1.0 - light) + vec4(light);

    // The inner shadow: dark at the edge of the shape moved by the offset, fading out shadowSize in from it
    float s = shadowOpacity * (1.0 - smoothstep(0.0, max(shadowSize, 0.001), fromEdgeAt(point - shadowOffset)));
    col = col * (1.0 - s) + vec4(shadowColor.rgb, 1.0) * s;

    // The border, measured in pixels in from the edge
    float b = borderOpacity * (1.0 - smoothstep(borderWidth, borderWidth + max(borderSoftness, 0.001), fromEdge));
    if (borderWidth <= 0.0)
        b = 0.0;
    col = col * (1.0 - b) + vec4(borderColor.rgb, 1.0) * b;

    // Smooth outer edge of the ball
    float inside = clamp(fromEdge + 0.5, 0.0, 1.0);
    fragColor = col * inside * qt_Opacity;
}
