#version 440

// Draws the glass orb of GlassButton.qml: the button's content, seen through a ball of glass.
// Given a tab size, it's instead a rectangle with a tab on top at the left, like ExpandedNavigationContainerItem's.
// The middle is magnified, the rim stretches and bends it outward, and the colours split slightly near the edge.
// Wherever the bending looks past the content, it's see-through, so what's behind the button shows.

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
};

layout(binding = 1) uniform sampler2D source;

// The content at a point given in orb pixels; clear outside the content
vec4 content(vec2 orbPixel)
{
    vec2 uv = (orbPixel - contentOrigin) / contentSize;
    if (uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0)
        return vec4(0.0);
    return texture(source, uv);
}

// How far a point is outside a rounded box, in pixels; negative inside
float roundedBox(vec2 point, vec2 topLeft, vec2 size, float radius)
{
    vec2 d = abs(point - topLeft - size * 0.5) - size * 0.5 + radius;
    return length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - radius;
}

vec4 blurred(vec2 orbPixel)
{
    if (blurAmount <= 0.0)
        return content(orbPixel);
    vec4 sum = content(orbPixel);
    for (int i = 0; i < 8; i++) {
        float a = float(i) * 0.785398;
        sum += content(orbPixel + vec2(cos(a), sin(a)) * blurAmount);
    }
    return sum / 9.0;
}

void main()
{
    // The orb is a rounded rectangle whose corners are as round as they can be: a circle when square
    vec2 halfSize = orbSize * 0.5;
    float radius = min(halfSize.x, halfSize.y);
    vec2 q = (qt_TexCoord0 - 0.5) * orbSize;   // pixels from the middle
    vec2 p = q / halfSize;                     // -1 to 1 across the orb
    // Pixels in from the edge
    vec2 a = abs(q) - (halfSize - radius);
    float fromEdge = radius - length(max(a, 0.0)) - min(max(a.x, a.y), 0.0);
    if (tabSize.x > 0.0) {
        // The tab shape: the body below the tab, the tab (reaching down into the body, so its bottom corners are
        // hidden), and the inward curve where the tab's right side meets the body's top. Each piece reaches into
        // the ones next to it, so where they meet isn't taken for an edge (it would get the border).
        vec2 point = qt_TexCoord0 * orbSize;
        float c = max(cornerRadius, 0.5);
        float body = roundedBox(point, vec2(0.0, tabSize.y), vec2(orbSize.x, orbSize.y - tabSize.y), c);
        float tab = roundedBox(point, vec2(0.0), vec2(tabSize.x, tabSize.y + 2.0 * c), c);
        float curve = max(roundedBox(point, vec2(tabSize.x - c, tabSize.y - c), vec2(2.0 * c, 2.0 * c), 0.0),
                          c - length(point - vec2(tabSize.x + c, tabSize.y - c)));
        fromEdge = -min(min(body, tab), curve);
        radius = c;
    }
    // How near the edge it is: 0 deep inside, 1 at the edge
    float r = clamp(1.0 - fromEdge / radius, 0.0, 1.0);

    // How far into the bending rim this point is: 0 inside, 1 at the edge
    float e = 1.0 - smoothstep(0.0, max(distortionWidth, 0.001), fromEdge);
    // Near the rim the glass looks across less of the content, so it seems stretched outward.
    // A negative edgeDistortion does the opposite: the rim squeezes the content inward.
    float scale = max(0.02, 1.0 - edgeDistortion * e * e) / magnification;
    float fringe = colorFringe * e;

    vec4 g = blurred(halfSize + q * scale);
    float red = blurred(halfSize + q * scale * (1.0 + fringe)).r;
    float blue = blurred(halfSize + q * scale * (1.0 - fringe)).b;
    vec4 col = vec4(red, g.g, blue, g.a);

    // Tint the content only, so empty space stays clear
    col.rgb = mix(col.rgb, tint.rgb * col.a, tintOpacity);

    // Light caught inside the rim, and the shiny spot
    float glow = innerGlow * pow(smoothstep(0.6, 1.0, r), 2.0);
    float shine = highlightStrength * (1.0 - smoothstep(0.0, max(highlightSize, 0.001), length(q - highlightPosition * halfSize)));
    // The sheen: a soft crescent just inside the rim, on the side facing away from the shiny spot
    vec2 away = length(highlightPosition) > 0.001 ? -normalize(highlightPosition) : vec2(0.7071);
    float facing = max(dot(normalize(p + 1e-5), away), 0.0);
    float band = smoothstep(0.55, 0.88, r) * (1.0 - 0.6 * smoothstep(0.93, 1.0, r));
    float sheen = rimSheen * band * facing * facing;
    float light = clamp(glow + shine + sheen, 0.0, 1.0);
    col = col * (1.0 - light) + vec4(light);

    // The border, measured in pixels in from the edge
    float b = borderOpacity * (1.0 - smoothstep(borderWidth, borderWidth + max(borderSoftness, 0.001), fromEdge));
    if (borderWidth <= 0.0)
        b = 0.0;
    col = col * (1.0 - b) + vec4(borderColor.rgb, 1.0) * b;

    // Smooth outer edge of the ball
    float inside = clamp(fromEdge + 0.5, 0.0, 1.0);
    fragColor = col * inside * qt_Opacity;
}
