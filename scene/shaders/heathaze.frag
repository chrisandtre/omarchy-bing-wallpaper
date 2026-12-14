#version 440
// Heat haze: the picture seen through rising hot air. Each pixel is taken
// from a point a pixel or two away, along ripples that climb slowly; finest
// and quickest at the horizon (a long look through hot air), broader towards
// the bottom of the screen. Nothing above the horizon moves.
//
// Built into heathaze.frag.qsb with Qt's shader compiler:
//   qsb --qt6 -o heathaze.frag.qsb heathaze.frag
// tests/omarchy-check.sh checks the two still match.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;      // seconds
    float strength;  // 0..1, already shaped into gusts
    float horizon;   // where the horizon is on screen, 0 top .. 1 bottom
    float aspect;    // width / height
    float amp;       // the largest shift, as a fraction of the height
};

layout(binding = 1) uniform sampler2D source;

void main() {
    vec2 uv = qt_TexCoord0;
    float below = uv.y - horizon;
    // In from just above the horizon, strongest just under it, half as
    // strong by the foreground.
    float w = smoothstep(-0.015, 0.035, below) * mix(1.0, 0.5, smoothstep(0.04, 0.55, below));
    float s = strength * w;
    if (s < 0.002) {
        fragColor = texture(source, uv) * qt_Opacity;
        return;
    }
    float depth = clamp(below / max(0.05, 1.0 - horizon), 0.0, 1.0);  // 0 far .. 1 near
    float f = mix(320.0, 110.0, depth);
    float y = uv.y + time * mix(0.006, 0.016, depth);
    float x = uv.x * aspect;
    float n = sin(y * f + 2.0 * sin(x * 19.0 + time * 0.7))
            + 0.6 * sin(y * f * 1.71 - x * 29.0 + time * 1.3)
            + 0.35 * sin(x * 53.0 + y * f * 0.47 - time * 2.1);
    float m = sin(y * f * 0.83 + x * 11.0 - time * 0.9);
    vec2 d = vec2(n * 0.45 / aspect, m * 0.35) * amp * s;
    fragColor = texture(source, clamp(uv + d, vec2(0.0), vec2(1.0))) * qt_Opacity;
}
