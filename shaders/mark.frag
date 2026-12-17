#version 440

// A component you're on, as marked in the lens (Workspace.qml standIns), like the prototype's (lens/map.js): always
// glowing in its group's colour, what's in it blurred smooth, and greyed, its icon and name in the middle, in the colour
// that reads best there.
// The item is the component with room round it on every side for the glow; the component sits in its middle.

// Where this pixel is in the item: (0, 0) at the top left, (1, 1) at the bottom right
layout(location = 0) in vec2 qt_TexCoord0;
// Its colour, premultiplied by its opacity, as Qt Quick expects
layout(location = 0) out vec4 fragColor;

// The values Workspace.qml gives it: Qt's own two first, then each property of the ShaderEffect with the same name.
// Sizes are in workspace pixels.
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The item's size: the component and the room round it
    vec2 itemSize;
    // The component's size, in the item's middle, and its corners' radius
    vec2 boxSize;
    float corner;
    // How many workspace pixels one window pixel takes in the lens: the blur and the glow are as wide there at any zoom
    float windowPixel;
    // How many of the picture's pixels one workspace pixel takes
    float pictureScale;
    // The component's background, under its edges, which the blur makes see-through
    vec4 card;
    // Its group's glow colour
    vec4 glowColor;
    // The size of the picture of its icon and name, in window pixels
    vec2 labelSize;
    // 1 when its icon and name are shown, 0 when it's seen too small for them
    float labelShown;
};

// The component, as a picture, with smaller and smaller copies of itself (mipmaps)
layout(binding = 1) uniform sampler2D source;
// Its icon and name, as a picture: only its shape is used, not its colour
layout(binding = 2) uniform sampler2D label;

// How far a point is from the edge of a rounded rectangle this size (half its width and height) round (0, 0), with
// corners this round: below 0 inside it, 0 on its edge, above 0 outside it
float roundedBoxDistance(vec2 p, vec2 halfSize, float r) {
    vec2 q = abs(p) - halfSize + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// The average of a picture this size at `count` points, evenly spaced on a circle of this radius round `at`, the first
// this far round it (`turn`, in steps between points), read from its copy `level` times halved. Nothing past its edges.
vec4 ring(sampler2D picture, vec2 size, vec2 at, float radius, int count, float turn, float level) {
    vec4 sum = vec4(0.0);
    for (int i = 0; i < count; i++) {
        float angle = 6.2831853 * (float(i) + turn) / float(count);
        vec2 spot = (at + radius * vec2(cos(angle), sin(angle))) / size;
        vec2 within = step(vec2(0.0), spot) * step(spot, vec2(1.0));
        sum += textureLod(picture, spot, level) * within.x * within.y;
    }
    return sum / float(count);
}

// The same picture blurred by this much, at `at`: the average of three circles round it, as in veil.frag
vec4 blurredAt(sampler2D picture, vec2 size, vec2 at, float blur, float level) {
    return (ring(picture, size, at, 0.6 * blur, 6, 0.0, level) + ring(picture, size, at, 1.18 * blur, 10, 0.5, level)
            + ring(picture, size, at, 1.9 * blur, 14, 0.0, level)) / 3.0;
}

// What's in the component (premultiplied) over its background, under half a light grey (the prototype's Grey 200)
vec3 greyed(vec4 content) {
    return mix(card.rgb * (1.0 - content.a) + content.rgb, vec3(0.902, 0.910, 0.922), 0.5);
}

// How bright a colour is to the eye, 0..1, and how much two brightnesses stand out from each other, 1 (not at all) to 21
// (black on white): the web's standard measures (WCAG)
float brightness(vec3 c) {
    vec3 light = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(0.04045, c));
    return dot(light, vec3(0.2126, 0.7152, 0.0722));
}
float contrast(float a, float b) {
    return (max(a, b) + 0.05) / (min(a, b) + 0.05);
}

// The colour for its icon and name, like the prototype's (lens/map.js inkFor()): blue where it reads well on what's behind
// them, else white or nearly black, whichever reads better. What's behind them: the average of 15 points, 5 across and 3
// down, read from a copy of the picture so small that each stands for all that's round it.
const vec3 white = vec3(1.0);
vec3 inkColor() {
    vec2 area = vec2(min(0.86 * boxSize.x, 180.0 * windowPixel), labelSize.y * windowPixel);
    float level = max(0.0, log2(area.x / 5.0 * pictureScale));
    vec3 sum = vec3(0.0);
    for (int across = 0; across < 5; across++) {
        for (int down = 0; down < 3; down++) {
            vec2 spot = vec2(float(across) / 4.0 - 0.5, float(down) / 2.0 - 0.5) * 0.8;
            sum += greyed(textureLod(source, 0.5 + spot * area / boxSize, level));
        }
    }
    float behind = brightness(sum / 15.0);
    const vec3 blue = vec3(0.298, 0.322, 0.843), dark = vec3(0.114, 0.114, 0.122);
    if (contrast(brightness(blue), behind) >= 4.5)
        return blue;
    return contrast(1.0, behind) >= contrast(brightness(dark), behind) ? white : dark;
}

void main() {
    // Where this pixel is on the component, and how far from its edge
    vec2 at = qt_TexCoord0 * itemSize - (itemSize - boxSize) * 0.5;
    float fromEdge = roundedBoxDistance(at - boxSize * 0.5, boxSize * 0.5, corner);

    // The glow: light spreading softly from the component, as if its shape were blurred by 13 window pixels, laid twice
    // (that share of a blurred straight edge's light reaches this far out from it)
    float away = max(fromEdge, 0.0) / (13.0 * windowPixel);
    float spread = 0.5 * exp(-0.717 * away - 0.416 * away * away);
    float glow = 1.0 - (1.0 - spread) * (1.0 - spread);

    // What's in it, blurred by 9 window pixels and greyed. It's read from the copy of the picture where that's about a pixel
    // and a half: small text leaves a fine weave when it's read from a sharper one.
    float blur = 9.0 * windowPixel;
    float level = max(0.0, log2(blur * pictureScale / 1.6));
    vec3 inside = greyed(blurredAt(source, boxSize, at, blur, level));

    // Its icon and name, in the middle, with a faint soft edge round them so they read on what varies behind them: white
    // round blue or dark ones, black round white ones
    vec2 onLabel = (at - boxSize * 0.5) / windowPixel + labelSize * 0.5;
    if (labelShown > 0.5 && all(greaterThan(onLabel, vec2(0.0))) && all(lessThan(onLabel, labelSize))) {
        vec3 ink = inkColor();
        vec4 halo = ink == white ? vec4(vec3(0.0), 0.35) : vec4(white, 0.6);
        inside = mix(inside, halo.rgb, halo.a * blurredAt(label, labelSize, onLabel, 1.5, 0.0).a);
        inside = mix(inside, ink, textureLod(label, onLabel / labelSize, 0.0).a);
    }

    // The component inside its edge (smooth over one screen pixel), its glow outside it
    float edge = clamp(0.5 - fromEdge / max(fwidth(fromEdge), 1e-4), 0.0, 1.0);
    fragColor = mix(vec4(glowColor.rgb, 1.0) * glow, vec4(inside, 1.0), edge) * qt_Opacity;
}
