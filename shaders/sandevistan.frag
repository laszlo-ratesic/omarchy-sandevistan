#version 440
// SANDEVISTAN // ENGAGE
// Three acts over one frozen frame of the real desktop:
//   prog   0→1  charge: time dilates outward from the centre in a ripple; the
//               frame splits into chromatic afterimages and starts to slip.
//   cover  0→1  inhale: the whole frame collapses onto one white-hot line.
//   reveal 0→1  surge: the line tears open top and bottom, and the live,
//               fully powered desktop is behind it.
// Between cover and reveal the field holds black with a breathing hex lattice
// while the machine reconfigures underneath (modeset, theme, profiles).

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

const vec3 ORANGE  = vec3(1.0, 0.302, 0.0);    // #ff4d00
const vec3 CYAN    = vec3(0.0, 0.898, 1.0);    // #00e5ff
const vec3 MAGENTA = vec3(1.0, 0.2, 0.533);    // #ff3388
const vec3 GREEN   = vec3(0.24, 0.86, 0.52);   // #3ddc84
const vec3 VOID    = vec3(0.012, 0.016, 0.031);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float hash1(float n) { return fract(sin(n) * 43758.5453); }

vec3 tex(vec2 uv) {
    if (captured < 0.5) return VOID;
    // Out-of-frame samples fade to the void instead of smearing the edge.
    vec2 e = step(vec2(0.0), uv) * step(uv, vec2(1.0));
    return texture(src, clamp(uv, 0.0, 1.0)).rgb * (e.x * e.y);
}

// Hex lattice distance (pointy-top), for the hold field.
float hexEdge(vec2 p) {
    const vec2 s = vec2(1.0, 1.7320508);
    vec2 a = mod(p, s) - s * 0.5;
    vec2 b = mod(p - s * 0.5, s) - s * 0.5;
    vec2 g = dot(a, a) < dot(b, b) ? a : b;
    vec2 q = abs(g);
    float d = max(dot(q, s * 0.5), q.x);
    return 0.5 - d;
}

void main() {
    vec2 uv = qt_TexCoord0;
    vec2 c = vec2(0.5);
    vec2 d = uv - c;
    vec2 da = vec2(d.x * aspect, d.y);
    float r = length(da);
    vec2 dir = r > 0.0001 ? normalize(d) : vec2(0.0);

    float p = prog;
    float pe = p * p * (3.0 - 2.0 * p);

    // ---- Act I: charge ---------------------------------------------------
    // Acceleration: a slow push-in that keeps building.
    vec2 suv = c + d / (1.0 + 0.045 * pe);

    // Time-dilation ring, a lens that sweeps from the centre past the corners.
    float R = pe * 1.25;
    float ring = exp(-pow((r - R) * 14.0, 2.0)) * (1.0 - smoothstep(0.85, 1.0, p));
    suv -= dir * ring * 0.028;

    // Slip: horizontal bands lose sync as the charge peaks.
    float glitch = smoothstep(0.45, 1.0, p);
    float band = floor(uv.y * 46.0) + floor(time * 24.0) * 7.0;
    float bh = hash1(band);
    if (bh > 1.0 - glitch * 0.35) {
        suv.x += (hash1(band + 3.1) - 0.5) * 0.09 * glitch;
    }

    // Chromatic aberration grows from the edges inward.
    float ca = (0.0015 + 0.022 * pe * pe) * (0.35 + r * 1.6) + ring * 0.012;
    vec3 col;
    col.r = tex(suv + dir * ca).r;
    col.g = tex(suv).g;
    col.b = tex(suv - dir * ca).b;

    // Afterimages: the Sandevistan trail. Two ghosts lag behind the frame,
    // one magenta, one green, sliding further out as time stretches.
    float lag = 0.018 * pe;
    vec3 g1 = tex(suv + vec2(lag * 1.0, lag * 0.25));
    vec3 g2 = tex(suv - vec2(lag * 1.6, -lag * 0.15));
    float l1 = dot(g1, vec3(0.299, 0.587, 0.114));
    float l2 = dot(g2, vec3(0.299, 0.587, 0.114));
    col = max(col, l1 * MAGENTA * 0.85 * pe);
    col = max(col, l2 * GREEN * 0.75 * pe);

    // Heat: grade warm, lift the ring into an orange shockwave.
    col = mix(col, col * vec3(1.18, 0.92, 0.80), pe * 0.6);
    col += ORANGE * ring * (0.55 + 0.45 * pe);
    col += CYAN * exp(-pow((r - R + 0.035) * 30.0, 2.0)) * 0.25 * (1.0 - p);

    // Energy at the frame edge.
    vec2 ed = abs(d) * 2.0;
    float edge = smoothstep(0.78, 1.0, max(ed.x, ed.y));
    col += ORANGE * edge * pe * (0.35 + 0.25 * sin(time * 18.0));

    // Fine scanlines and grain riding the charge.
    col *= 1.0 - 0.06 * pe * (0.5 + 0.5 * sin(uv.y * res.y * 3.14159));
    col += (hash(uv * res + time) - 0.5) * 0.05 * pe;

    // ---- Act II: inhale ---------------------------------------------------
    float k = cover;
    if (k > 0.0) {
        // Vertical collapse onto the centre line, brightening as it narrows.
        float h = max(1.0 - k * 0.995, 0.004);
        float y = (uv.y - 0.5) / h + 0.5;
        vec2 cuv = vec2(c.x + (uv.x - c.x) * (1.0 + 0.15 * k), y);
        vec3 squeezed;
        squeezed.r = tex(cuv + vec2(ca * (1.0 + 4.0 * k), 0.0)).r;
        squeezed.g = tex(cuv).g;
        squeezed.b = tex(cuv - vec2(ca * (1.0 + 4.0 * k), 0.0)).b;
        float inside = step(0.0, y) * step(y, 1.0);
        squeezed = squeezed * inside * (1.0 + 2.5 * k * k);
        squeezed = mix(squeezed, ORANGE * 1.4, smoothstep(0.55, 1.0, k) * inside);
        col = mix(col, squeezed, smoothstep(0.0, 0.08, k));
        // The core line left behind.
        float line = exp(-pow((uv.y - 0.5) * res.y / (2.0 + 10.0 * (1.0 - k)), 2.0));
        col += mix(ORANGE, vec3(1.0, 0.85, 0.7), k) * line * k * 1.2;
        col = mix(col, VOID + ORANGE * line * 1.1, smoothstep(0.92, 1.0, k));
    }

    float alpha = 1.0;

    // ---- Hold field and Act III: surge -------------------------------------
    if (k >= 1.0) {
        // Breathing hex lattice in the void.
        vec2 hp = vec2(uv.x * aspect, uv.y) * 22.0;
        float he = hexEdge(hp);
        float lat = smoothstep(0.06, 0.0, abs(he - 0.02));
        float breathe = 0.5 + 0.5 * sin(time * 5.0 - r * 9.0);
        vec3 field = VOID + ORANGE * lat * 0.13 * breathe * smoothstep(0.75, 0.1, r);
        float line = exp(-pow((uv.y - 0.5) * res.y / 2.0, 2.0));
        field += ORANGE * line * (0.9 + 0.1 * sin(time * 40.0));
        col = field;

        float q = reveal;
        if (q > 0.0) {
            float qe = 1.0 - pow(1.0 - q, 2.2);
            float open = qe * 0.56;                    // half-height of the tear
            float dy = abs(uv.y - 0.5);
            float front = dy - open;                   // <0 inside the tear
            float frontGlow = exp(-pow(front * res.y / 7.0, 2.0)) * (1.0 - q);
            float trail = exp(-max(-front, 0.0) * 22.0) * step(front, 0.0) * (1.0 - q);

            // Streaks: motion trails dragged behind each front.
            float s = hash(vec2(floor(uv.x * res.x / 3.0), floor(uv.y * 90.0)));
            float streak = step(0.985 - 0.03 * (1.0 - q), s) * trail;

            vec3 fringe = mix(ORANGE, CYAN, smoothstep(0.3, 1.0, q));
            vec3 pre;   // premultiplied colour
            if (front < 0.0) {
                // Inside the tear: transparent onto the live desktop, with an
                // energised wash that drains as the surge completes.
                alpha = clamp(0.30 * trail + streak * 0.8 + 0.05 * (1.0 - q), 0.0, 1.0);
                pre = ORANGE * 0.30 * trail + fringe * streak * 0.8 + MAGENTA * 0.04 * (1.0 - q);
            } else {
                // Outside: the void, dimming away as the tear finishes.
                alpha = 1.0 - smoothstep(0.7, 1.0, q);
                pre = col * alpha;
            }
            // The fronts themselves: additive, chromatic.
            pre += fringe * frontGlow * 1.5;
            pre.r += ORANGE.r * exp(-pow((front - 0.004) * res.y / 5.0, 2.0)) * (1.0 - q) * 0.6;
            pre.b += CYAN.b * exp(-pow((front + 0.004) * res.y / 5.0, 2.0)) * (1.0 - q) * 0.6;
            alpha = clamp(max(alpha, frontGlow), 0.0, 1.0);
            fragColor = vec4(clamp(pre, 0.0, 1.0), alpha) * qt_Opacity;
            return;
        }
    }

    alpha = clamp(alpha, 0.0, 1.0) * qt_Opacity;
    fragColor = vec4(clamp(col, 0.0, 1.0) * alpha, alpha);
}
