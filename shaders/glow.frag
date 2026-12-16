#version 440

// The glow under a component on the workspace (ComponentFrame.qml), drawn pixel by pixel, like the prototype's
// (surface/glow.js): soft light on the surface round the component, following its rounded corners. It's filled: as
// strong under the component as at its edge (where the component hides it), never a ring with a hole, then it fades
// out past the edge: a bright part close to it that falls off quickly, a soft tail that reaches farther, and a faint
// wide halo, with a gentle end far out so it never stops at a line.
// The prototype also lit the scratches of its metal surface with it; ours has no metal, so that part is left out.
// Hovered, it wakes: stronger, and reaching farther. Held and carried by a drag, it's at its strongest and widest.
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
    // How hovered it is: 0 not at all, 1 fully (ComponentFrame.qml eases it between the two)
    float hover;
    // How held it is, picked up and carried by a drag: 0 not at all, 1 fully (eased the same way)
    float held;
    // The ripples once it's let go, one as each side comes down: how far each has gone, 0 starting at the edge, 1 gone.
    // The touched side's (ripple) and the opposite side's (rippleFar), which comes down first.
    float ripple;
    float rippleFar;
    // The way the touched side's goes: out of that side (a unit vector). The opposite side's goes the other way.
    vec2 rippleDir;
};

// How far a point is from the edge of a rounded rectangle this size (half its width and height) round (0, 0), with
// corners this round: below 0 inside it, 0 on its edge, above 0 outside it
float roundedBoxDistance(vec2 p, vec2 halfSize, float r) {
    vec2 q = abs(p) - halfSize + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}

// How much a ripple covers here: one this far gone (0 to 1), out of the side this way (dir), at a pixel this way from
// the middle (n, a unit vector, the box squashed to a square) and this far past the edge (d). Strongest straight out
// of that side, a little round the corners, nothing on the other side.
float rippleOut(float progress, vec2 n, vec2 dir, float d) {
    float r = clamp(progress, 0.0, 1.0);
    float facing = smoothstep(-0.1, 0.9, dot(n, dir));
    float front = reach * mix(0.3, 4.0, r);
    float band = exp(-pow((d - front) / (reach * mix(0.8, 1.8, r)), 2.0));
    float left = exp(-d / reach) * (1.0 - r);
    return facing * pow(1.0 - r, 1.5) * (band * 0.4 + left * 0.2);
}

void main() {
    // This pixel's place from the component's middle, and how far it is past its edge (0 on it and under it: filled)
    vec2 p = (qt_TexCoord0 - 0.5) * itemSize;
    float d = max(roundedBoxDistance(p, boxSize * 0.5, min(corner, min(boxSize.x, boxSize.y) * 0.5)), 0.0);

    // How much it has woken, like the prototype's (surface/glow.js): 0.35 fully hovered, 1 fully held, 0 resting;
    // whichever is more
    float awake = max(0.35 * hover, held);
    // How far it falls off: at rest, 0.6 of its reach; awake, farther (at 0.35, 0.775 of it, about 30% farther; at 1,
    // 1.1 of it), and held, 15% farther again (the prototype's SPREAD)
    float u = reach * mix(0.6, 1.1, awake) * (1.0 + 0.15 * held);
    // The bright part close to the edge, and the soft tail past it
    float tight = exp(-d * d / (u * u * 0.5)) * 0.55 + exp(-d / u) * 0.45;
    // The faint wide halo
    float wide = exp(-d / (u * 2.5));
    // Its gentle end: all of it until 5.6 reaches out, nothing at 8 (the item's room ends there)
    float end = 1.0 - smoothstep(0.7, 1.0, d / (reach * 8.0));

    // A glow with hardly any colour of its own (white): stronger, so it shows on the light grey surface, and its colour
    // nearly white. 1 for white or grey, 0 for a clear colour.
    float pale = 1.0 - smoothstep(0.05, 0.22, max(color.r, max(color.g, color.b)) - min(color.r, min(color.g, color.b)));
    // Awake, it's stronger: from its strength at rest up toward 0.7, smoothly (fully hovered, about twice as strong)
    float k = mix(strength, 0.7, awake * awake * (3.0 - 2.0 * awake)) * end * (1.0 + 1.8 * pale);
    // How much it covers here: the bright part and tail, and the halo (a tenth of it, more when it's white)
    float a = k * (tight * 0.62 + wide * 0.1 * (1.0 + 1.2 * pale));

    // The ripples: each a soft band of light leaving its side, travelling out 4 reaches and fading as it goes
    vec2 n = p / max(boxSize * 0.5, vec2(1.0));
    n /= max(length(n), 0.0001);
    a += (rippleOut(ripple, n, rippleDir, d) + rippleOut(rippleFar, n, -rippleDir, d)) * (1.0 + pale) * end;

    a = clamp(a, 0.0, 0.92);
    vec3 c = mix(color.rgb, vec3(1.0), pale * 0.9);

    fragColor = vec4(c * a, a) * qt_Opacity;
}
