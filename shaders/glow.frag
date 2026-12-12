#version 440

// The glow under a component on the workspace (ComponentFrame.qml), drawn pixel by pixel, like the prototype's
// (surface/glow.js): soft light on the surface round the component, following its rounded corners. It's filled: as
// strong under the component as at its edge (where the component hides it), never a ring with a hole, then it fades
// out past the edge: a bright part close to it that falls off quickly, a soft tail that reaches farther, and a faint
// wide halo, with a gentle end far out so it never stops at a line.
// The prototype also lit the scratches of its metal surface with it; ours has no metal, so that part is left out.
// The item is the component with room round it on every side for the glow; the component sits in its middle.

// Where this pixel is in the item: (0, 0) at the top left, (1, 1) at the bottom right
layout(location = 0) in vec2 qt_TexCoord0;
// Its colour, premultiplied by its opacity, as Qt Quick expects
layout(location = 0) out vec4 fragColor;

// The values ComponentFrame.qml gives it: Qt's own two first, then each property of the ShaderEffect with the same
// name. Sizes are in workspace pixels.
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The item's size: the component and the room round it
    vec2 itemSize;
    // The component's size, in the item's middle
    vec2 boxSize;
    // Its corners' radius
    float corner;
    // How far the glow reaches out from its edge (the prototype's width, its R): it's mostly gone 3 times as far out
    float reach;
    // How strong it is: the prototype's 0.15 at rest
    float strength;
    // Its colour
    vec4 color;
};

// How far a point is from the edge of a rounded rectangle this size (half its width and height) round (0, 0), with
// corners this round: below 0 inside it, 0 on its edge, above 0 outside it
float roundedBoxDistance(vec2 p, vec2 halfSize, float r) {
    vec2 q = abs(p) - halfSize + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

void main() {
    // This pixel's place from the component's middle, and how far it is past its edge (0 on it and under it: filled)
    vec2 p = (qt_TexCoord0 - 0.5) * itemSize;
    float d = max(roundedBoxDistance(p, boxSize * 0.5, min(corner, min(boxSize.x, boxSize.y) * 0.5)), 0.0);

    // How far it falls off: at rest, 0.6 of its reach, the prototype's
    float u = reach * 0.6;
    // The bright part close to the edge, and the soft tail past it
    float tight = exp(-d * d / (u * u * 0.5)) * 0.55 + exp(-d / u) * 0.45;
    // The faint wide halo
    float wide = exp(-d / (u * 2.5));
    // Its gentle end: all of it until 5.6 reaches out, nothing at 8 (the item's room ends there)
    float end = 1.0 - smoothstep(0.7, 1.0, d / (reach * 8.0));

    // A glow with hardly any colour of its own (white): stronger, so it shows on the light grey surface, and its colour
    // nearly white. 1 for white or grey, 0 for a clear colour.
    float pale = 1.0 - smoothstep(0.05, 0.22, max(color.r, max(color.g, color.b)) - min(color.r, min(color.g, color.b)));
    float k = strength * end * (1.0 + 1.8 * pale);
    // How much it covers here: the bright part and tail, and the halo (a tenth of it, more when it's white)
    float a = clamp(k * (tight * 0.62 + wide * 0.1 * (1.0 + 1.2 * pale)), 0.0, 0.92);
    vec3 c = mix(color.rgb, vec3(1.0), pale * 0.9);

    fragColor = vec4(c * a, a) * qt_Opacity;
}
