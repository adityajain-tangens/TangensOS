#version 440

// The veil over everything behind the lens while it's large (Main.qml), so it steps back: a slight blur, and a little paler.
// Like the prototype's (style.css #lens-veil): blurred by 1.6 pixels, under 30% of a pale grey.
// Qt's own blur (MultiEffect) leaves faint copies of text beside it when it blurs this little, so it's done here.

// Where this pixel is in the picture: (0, 0) at the top left, (1, 1) at the bottom right
layout(location = 0) in vec2 qt_TexCoord0;
// Its colour, premultiplied by its opacity, as Qt Quick expects
layout(location = 0) out vec4 fragColor;

// The values Main.qml gives it: Qt's own two first, then each property of the ShaderEffect with the same name
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    // The window's size, in pixels
    vec2 itemSize;
    // How much of the veil there is: 0 none, 1 all of it
    float amount;
};

// Everything behind the lens, as a picture
layout(binding = 1) uniform sampler2D source;

// The average of the picture at `count` points, evenly spaced on a circle this many pixels round this one, the first
// this far round it (`turn`, in steps between points)
vec4 ring(float radius, int count, float turn) {
    vec4 sum = vec4(0.0);
    for (int i = 0; i < count; i++) {
        float angle = 6.2831853 * (float(i) + turn) / float(count);
        sum += texture(source, qt_TexCoord0 + radius * vec2(cos(angle), sin(angle)) / itemSize);
    }
    return sum / float(count);
}

void main() {
    vec4 sharp = texture(source, qt_TexCoord0);
    // Blurred: the average of three circles round this pixel, at distances chosen so it comes out as the prototype's blur
    // does, and turned against each other so no shape in the picture is seen repeated
    const float blur = 1.6;
    vec4 blurred = (ring(0.6 * blur, 6, 0.0) + ring(1.18 * blur, 10, 0.5) + ring(1.9 * blur, 14, 0.0)) / 3.0;
    // ... and paler: 30% of the prototype's pale grey over it
    vec4 veiled = mix(blurred, vec4(0.961, 0.969, 0.976, 1.0), 0.3);
    fragColor = mix(sharp, veiled, amount) * qt_Opacity;
}
