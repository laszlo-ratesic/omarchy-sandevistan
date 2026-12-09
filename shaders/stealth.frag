#version 440
// STEALTH // GO DARK
// The inverse temperament of Sandevistan: no centre, no shockwave. Order.
//   prog   0→1  drain: colour bleeds out from the edges inward; the residual
//               noise of the powered state (grain, fringing) quiets to nothing;
//               the frame is a grid of systems, and they switch off one by one,
//               each leaving a brief cold outline as it goes.
//   cover  0→1  the last cells go out; a single steel reticle remains.
//   reveal 0→1  the desktop surfaces from the dark through an ordered dither,
//               rising from below, like a display waking at minimum power.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float prog;
    float cover;
    float reveal;
    float time;
    float aspect;
    float captured;
    vec2 res;
};

layout(binding = 1) uniform sampler2D src;

const vec3 STEEL = vec3(0.435, 0.639, 0.690);   // #6fa3b0
const vec3 VOID  = vec3(0.012, 0.016, 0.020);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }

vec3 tex(vec2 uv) {
    if (captured < 0.5) return VOID;
    return texture(src, clamp(uv, 0.0, 1.0)).rgb;
}

float bayer4(vec2 p) {
    ivec2 i = ivec2(mod(p, 4.0));
    int idx = i.x + i.y * 4;
    const float m[16] = float[16](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
                                  3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);
    return (m[idx] + 0.5) / 16.0;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 d = uv - 0.5;
    vec2 ed = abs(d) * 2.0;
    float edgeDist = max(ed.x, ed.y);          // 0 centre → 1 frame edge
    float p = prog;

    // ---- Act I: drain -------------------------------------------------------
    // Residual noise from the powered state, fading as we go quiet.
    float noise = 1.0 - smoothstep(0.0, 0.55, p);
    float ca = 0.0025 * noise;
    vec3 col;
    col.r = tex(uv + vec2(ca, 0.0)).r;
    col.g = tex(uv).g;
    col.b = tex(uv - vec2(ca, 0.0)).b;
    col += (hash(uv * res + floor(time * 60.0)) - 0.5) * 0.07 * noise;

    // Desaturation sweeps from the frame edge to the centre.
    float drain = clamp(p * 1.4 - (1.0 - edgeDist) * 0.5, 0.0, 1.0);
    float lum = dot(col, vec3(0.299, 0.587, 0.114));
    vec3 cold = mix(vec3(lum), lum * vec3(0.80, 0.94, 1.0), 0.6);
    col = mix(col, cold, drain);
    col *= 1.0 - 0.35 * drain;                  // lower the lights
    col = mix(col, vec3(lum) * 0.8 + 0.03, 0.15 * drain);   // flatten contrast

    // Systems grid: cells power down in a quiet cascade, edges first.
    vec2 grid = vec2(floor(16.0 * aspect + 0.5), 16.0);
    vec2 cell = floor(uv * grid);
    vec2 cuv = fract(uv * grid);
    vec2 cc = (cell + 0.5) / grid - 0.5;
    float cdist = max(abs(cc.x), abs(cc.y)) * 2.0;
    float tOff = 0.18 + hash(cell) * 0.45 + (1.0 - cdist) * 0.30;
    float off = smoothstep(tOff, tOff + 0.10, p);
    // A cold outline flashes on each cell as it shuts off, then fades.
    vec2 cpx = min(cuv, 1.0 - cuv) * res / grid;
    float outline = step(min(cpx.x, cpx.y), 1.2);
    float flare = off * (1.0 - off) * 4.0;
    col = mix(col, VOID, off);
    col += STEEL * outline * flare * 0.45;

    // ---- Act II: last light -------------------------------------------------
    float k = cover;
    col = mix(col, VOID, k);

    float alpha = 1.0;

    if (k >= 1.0) {
        // Standby field: a sparse dot matrix and a slow reticle sweep.
        vec2 px = uv * res;
        vec2 dm = mod(px, 28.0) - 14.0;
        float dot_ = smoothstep(1.6, 0.6, length(dm));
        vec2 ca2 = vec2(d.x * aspect, d.y);
        float r = length(ca2);
        float ang = atan(ca2.y, ca2.x);
        float sweep = fract((ang / 6.28318) - time * 0.45);
        float trail = pow(sweep, 10.0) * smoothstep(0.42, 0.0, r);
        vec3 field = VOID + STEEL * dot_ * (0.035 + 0.10 * trail);
        // Reticle ring.
        float ring = exp(-pow((r - 0.23) * res.y / 1.5, 2.0));
        field += STEEL * ring * 0.22;
        col = field;

        float q = reveal;
        if (q > 0.0) {
            // Rising, dithered surfacing: the threshold climbs from the bottom.
            float qe = 1.0 - pow(1.0 - q, 2.0);
            float h = (1.0 - uv.y);                         // 0 at bottom
            float level = qe * 1.45 - h * 0.45;             // bottom leads
            float b = bayer4(floor(px / 3.0));
            float shown = step(b, level);
            float edgeBand = step(b, level) * (1.0 - step(b, level - 0.08));
            alpha = 1.0 - shown;
            vec3 pre = col * alpha + STEEL * edgeBand * 0.30 * (1.0 - q);
            alpha = clamp(alpha + edgeBand * 0.30 * (1.0 - q), 0.0, 1.0);
            fragColor = vec4(pre, alpha) * qt_Opacity;
            return;
        }
    }

    alpha *= qt_Opacity;
    fragColor = vec4(clamp(col, 0.0, 1.0) * alpha, alpha);
}
