#version 440
// weather.frag -- real-time photographic atmosphere and weather for Bing Wallpaper.
//
// Samples the sharp original photograph (or an optional AI-repainted keyframe)
// and brings today's outside weather into the scene without ever replacing the
// sky with a hard mask or crushing glowing lights into mud.
//
// Built into weather.frag.qsb with Qt's shader compiler:
//   /usr/lib/qt6/bin/qsb --qt6 -o scene/shaders/weather.frag.qsb scene/shaders/weather.frag

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float time;         // seconds (stands still when no animated weather is active)
    float aspect;       // width / height
    float rain;         // 0..1
    float snow;         // 0..1
    float fog;          // 0..1
    float cloudCover;   // 0..1
    float storm;        // 0..1
    float lightning;    // 0..1 (flash envelope)
    float flashX;       // 0.15..0.85
    float wind;         // -1..1 (+ leans right)
    float sunElev;      // degrees (-60..90)
    float sunSide;      // -1 east/left, +1 west/right
    float heat;         // 0..1 (gust-shaped heat haze strength)
    float stars;        // 0..1 (clear dark night)
    float photoLum;     // 0..1 mean luminance of the original photo
    float photoWarmth;  // -0.3..0.3 mean (R - B) of the original photo
    float aiPainted;    // 0 = local grade + weather, 1 = AI frame (weather only)
};

layout(binding = 1) uniform sampler2D source;

// ---- Hash and smooth value noise (deterministic, no texture lookups)

float hash12(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * 0.1031);
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
}

float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash12(i);
    float b = hash12(i + vec2(1.0, 0.0));
    float c = hash12(i + vec2(0.0, 1.0));
    float d = hash12(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, -0.60, 0.60, 0.80);
    for (int i = 0; i < 4; i++) {
        v += a * vnoise(p);
        p = rot * p * 2.02 + vec2(17.1, 31.7);
        a *= 0.5;
    }
    return v;
}

float luma(vec3 c) {
    return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

// ---- Procedural slanted rain streak layer
// Returns streak alpha (0..1) for one depth plane.
float rainLayer(vec2 uv, float cols, float rows, float speed, float width, float tailLen, float seed, float density) {
    // Tilt opposite to wind so streaks lean in the wind's direction as they fall.
    float slant = wind * 0.22;
    vec2 p = vec2(uv.x * aspect + uv.y * slant, uv.y);

    // Per-column phase jitter breaks up any grid regularity.
    float colIdx = floor(p.x * cols);
    float colRand = hash12(vec2(colIdx, seed));
    float colSpeed = speed * (0.82 + 0.36 * colRand);

    vec2 g = vec2(p.x * cols, p.y * rows - time * colSpeed + colRand * 37.0);
    vec2 cell = floor(g);
    vec2 f = fract(g);

    vec2 rnd = hash22(cell + vec2(seed * 13.7, seed * 29.3));
    if (rnd.x > density) return 0.0;

    // Random horizontal offset inside the column and vertical offset inside the cell.
    float xOff = 0.18 + 0.64 * rnd.y;
    float dx = abs(f.x - xOff);

    // Thin razor-soft cross-section.
    float across = smoothstep(width, 0.0, dx);
    if (across <= 0.001) return 0.0;

    // Tapered streak: brightest near the falling tip (bottom = larger f.y),
    // fading smoothly upward along the tail.
    float head = 0.25 + 0.65 * hash12(cell + vec2(seed * 41.1, 7.3));
    float dist = head - f.y;
    if (dist < 0.0 || dist > tailLen) return 0.0;

    float along = smoothstep(tailLen, 0.0, dist) * smoothstep(0.0, 0.04, dist);
    // Slight brightness variation per drop so it breathes naturally.
    float vary = 0.55 + 0.45 * hash12(cell + vec2(3.1, seed * 19.7));
    return across * along * vary;
}

// ---- Procedural soft-bokeh snow layer
float snowLayer(vec2 uv, float scale, float fallSpeed, float swayAmp, float radius, float seed, float density) {
    vec2 p = vec2(uv.x * aspect, uv.y);
    float drift = wind * fallSpeed * 0.65;
    vec2 moved = vec2(p.x * scale - time * drift, p.y * scale - time * fallSpeed);
    vec2 cell = floor(moved);
    vec2 f = fract(moved);

    float outVal = 0.0;
    // Check 3x3 neighborhood so swaying flakes never clip at cell boundaries.
    for (int j = -1; j <= 1; j++) {
        for (int i = -1; i <= 1; i++) {
            vec2 nb = cell + vec2(float(i), float(j));
            vec2 rnd = hash22(nb + vec2(seed * 19.3, seed * 53.1));
            if (rnd.x > density) continue;
            float phase = rnd.y * 6.28318;
            float sway = sin(time * (0.9 + 0.7 * rnd.x) + phase) * swayAmp;
            vec2 center = vec2(float(i), float(j)) + vec2(0.5 + sway, 0.25 + 0.5 * hash12(nb + seed));
            float d = length(f - center);
            float r = radius * (0.65 + 0.7 * hash12(nb + vec2(seed, 11.7)));
            float flake = smoothstep(r, r * 0.15, d);
            outVal = max(outVal, flake * (0.55 + 0.45 * rnd.y));
        }
    }
    return outVal;
}

void main() {
    vec2 uv = qt_TexCoord0;

    // ---- 1. Heat haze (subtle rising ripples in the lower half on hot clear days)
    if (heat > 0.004) {
        float below = uv.y - 0.38;
        float mask = smoothstep(-0.02, 0.08, below) * mix(1.0, 0.5, smoothstep(0.08, 0.6, below));
        float s = heat * mask;
        if (s > 0.002) {
            float depth = clamp(below / 0.62, 0.0, 1.0);
            float freq = mix(280.0, 105.0, depth);
            float y = uv.y + time * mix(0.008, 0.018, depth);
            float x = uv.x * aspect;
            float n = sin(y * freq + 2.0 * sin(x * 18.0 + time * 0.7))
                    + 0.55 * sin(y * freq * 1.71 - x * 27.0 + time * 1.3);
            float m = sin(y * freq * 0.83 + x * 11.0 - time * 0.9);
            vec2 shift = vec2(n * 0.4 / aspect, m * 0.3) * (2.6 / 1080.0) * s;
            uv = clamp(uv + shift, vec2(0.0), vec2(1.0));
        }
    }

    vec3 orig = texture(source, uv).rgb;
    vec3 col = orig;

    // 0 at deep night, 1 in full daylight (smooth through civil twilight).
    float daylight = clamp((sunElev + 8.0) / 16.0, 0.0, 1.0);
    float nightAmt = smoothstep(4.0, -14.0, sunElev);

    // ---- 2. Photographic, highlight-preserving atmosphere grade
    // Skipped when showing an AI-repainted keyframe (it already has the hour's light).
    if (aiPainted < 0.5) {
        float lum = luma(col);
        float maxCh = max(col.r, max(col.g, col.b));
        float minCh = min(col.r, min(col.g, col.b));
        float sat = maxCh > 0.001 ? (maxCh - minCh) / maxCh : 0.0;

        // Warm bright lights (fairy lights, windows, street lamps, water reflections,
        // sunsets) are protected so night and storms never turn glowing scenes into mud.
        float warmGlow = clamp((col.r - col.b) * 1.5 + (col.g - col.b) * 0.45, 0.0, 1.0);
        float lightMask = smoothstep(0.42, 0.88, maxCh) * (0.45 + 0.55 * warmGlow);
        lightMask = clamp(lightMask, 0.0, 0.90);

        // Adaptive darkening: never crush an already-dark twilight/night photograph.
        float photoRoom = smoothstep(0.14, 0.55, photoLum);

        // 2a. Night & twilight: deep serene indigo shadows while lights keep glowing.
        if (nightAmt > 0.005) {
            float n = nightAmt * (0.30 + 0.70 * photoRoom);
            // Darken shadows/midtones gently (min ~0.46x on bright daytime shots,
            // ~0.78x on twilight shots), leaving bright lights nearly untouched.
            float expDark = mix(1.0 - 0.52 * n, 1.0 - 0.08 * n, lightMask);
            // Deep moonlit blue cast in shadows, neutral-warm in protected lights.
            vec3 nightTint = mix(vec3(0.76, 0.86, 1.12), vec3(1.04, 0.98, 0.90), lightMask);
            col *= expDark * mix(vec3(1.0), nightTint, n * 0.82);

            // Slight shadow desaturation at night, keeping glowing lights rich.
            float nLum = luma(col);
            float keepSat = mix(1.0 - 0.24 * n, 1.0 + 0.06 * n, lightMask);
            col = mix(vec3(nLum), col, keepSat);

            // Gentle natural top-down night sky deepening (zero mask edges, zero halos).
            float topGrad = smoothstep(0.55, 0.0, uv.y);
            col *= mix(1.0, 1.0 - 0.22 * n * (1.0 - lightMask), topGrad);
        }

        // 2b. Sunrise / Sunset golden warmth (only when sky isn't socked in).
        float golden = exp(-pow((sunElev - 1.5) / 6.5, 2.0)) * (1.0 - 0.78 * cloudCover);
        if (golden > 0.01) {
            // Skip piling orange onto a photo that is already strongly golden.
            float warmRoom = clamp(1.0 - smoothstep(0.05, 0.18, photoWarmth), 0.2, 1.0);
            float g = golden * warmRoom;
            vec3 warmTint = mix(vec3(1.03, 0.97, 0.93), vec3(1.12, 1.01, 0.86), smoothstep(0.15, 0.8, lum));
            col *= mix(vec3(1.0), warmTint, g * 0.75);

            // Soft horizon sunlight bloom on the sun's side (subtle screen blend).
            vec2 sunPos = vec2(0.5 + sunSide * 0.28, 0.34);
            vec2 d = (uv - sunPos) * vec2(aspect * 0.55, 1.1);
            float glow = exp(-dot(d, d) * 3.2) * g * 0.14;
            vec3 glowCol = sunSide < 0.0 ? vec3(1.0, 0.76, 0.54) : vec3(1.0, 0.68, 0.44);
            col = 1.0 - (1.0 - col) * (1.0 - glowCol * glow);
        }

        // 2c. Overcast / Cloudy: crisp, cool soft-diffused daylight (never milky mud).
        float overcast = smoothstep(0.40, 1.0, cloudCover);
        if (overcast > 0.01) {
            // Subtle cool skylight shift; preserve warm artificial lights.
            vec3 coolTint = mix(vec3(0.93, 0.96, 1.04), vec3(1.0), lightMask);
            col *= mix(vec3(1.0), coolTint, overcast * 0.55);
            // Gentle brightness softening under thick cloud (less at night).
            float dim = 1.0 - overcast * (0.09 * daylight + 0.04) * (1.0 - lightMask * 0.85);
            col *= dim;
            // Very light desaturation only on unlit midtones (~14% max).
            float oLum = luma(col);
            col = mix(vec3(oLum), col, mix(1.0 - 0.14 * overcast, 1.0, lightMask));
            // Smooth upper-frame overcast ceiling softening (no hard edges, no halos).
            float skySoft = smoothstep(0.42, 0.0, uv.y) * overcast * (0.12 + 0.08 * daylight);
            vec3 overcastTone = mix(vec3(0.08, 0.10, 0.14), vec3(0.56, 0.60, 0.66), daylight);
            col = mix(col, mix(col, overcastTone, 0.45), skySoft * (1.0 - lightMask));
        }

        // 2d. Rain & Storm wet-world physics: wet stone, roofs, and foliage get
        // slightly deeper and RICHER in contrast (never washed out!).
        float wet = clamp(rain * 0.85 + storm * 0.5, 0.0, 1.0);
        if (wet > 0.01) {
            // Slight cool slate ambient in shadows + subtle contrast richness.
            float wDark = 1.0 - (0.11 * rain + 0.10 * storm) * (1.0 - lightMask * 0.85);
            vec3 wetTint = mix(vec3(0.87, 0.93, 1.05), vec3(1.03, 0.99, 0.94), lightMask);
            col *= wDark * mix(vec3(1.0), wetTint, wet * 0.65);

            // Subtle S-curve contrast boost mimics wet surface sheen & deeper shadows.
            vec3 glossy = col * col * (3.0 - 2.0 * col);
            col = mix(col, glossy, 0.14 * wet * (1.0 - lightMask * 0.5));

            // Faint warm halation bloom around bright lights in wet night air!
            if (lightMask > 0.15) {
                vec2 px = vec2(3.5 / (1080.0 * aspect), 3.5 / 1080.0);
                vec3 blur = (
                    texture(source, clamp(uv + vec2( px.x,  0.0), 0.0, 1.0)).rgb +
                    texture(source, clamp(uv + vec2(-px.x,  0.0), 0.0, 1.0)).rgb +
                    texture(source, clamp(uv + vec2( 0.0,  px.y), 0.0, 1.0)).rgb +
                    texture(source, clamp(uv + vec2( 0.0, -px.y), 0.0, 1.0)).rgb
                ) * 0.25;
                col += blur * lightMask * wet * 0.16;
            }
        }

        // 2e. Snow crispness: clean, cool winter air.
        if (snow > 0.01) {
            vec3 winterTint = mix(vec3(0.92, 0.96, 1.05), vec3(1.0), lightMask);
            col *= mix(vec3(1.0), winterTint, snow * 0.45);
        }

        // Subtle atmospheric vignette at night / in storms (very restrained).
        float vigAmt = clamp(nightAmt * 0.22 + storm * 0.18 + rain * 0.06, 0.0, 0.32);
        if (vigAmt > 0.01) {
            vec2 centered = uv - 0.5;
            float vig = 1.0 - dot(centered, centered) * 0.95 * vigAmt;
            col *= clamp(vig, 0.65, 1.0);
        }
    }

    // ---- 3. Clear night stars (only in smooth, dark upper sky -- zero halo mask!)
    if (stars > 0.01 && uv.y < 0.48) {
        vec2 px = vec2(2.0 / (1080.0 * aspect), 2.0 / 1080.0);
        float cL = luma(orig);
        float rL = luma(texture(source, clamp(uv + vec2(px.x, 0.0), 0.0, 1.0)).rgb);
        float dL = luma(texture(source, clamp(uv + vec2(0.0, px.y), 0.0, 1.0)).rgb);
        float edge = abs(cL - rL) + abs(cL - dL);
        // Only place stars on smooth sky-like upper pixels (never over spires/trees/bright clouds).
        float skyLike = smoothstep(0.46, 0.06, uv.y)
                      * smoothstep(0.06, 0.012, edge)
                      * smoothstep(0.62, 0.22, cL);
        if (skyLike > 0.02) {
            vec2 sp = vec2(uv.x * aspect, uv.y) * 95.0;
            vec2 sc = floor(sp);
            vec2 sf = fract(sp);
            vec2 sr = hash22(sc + vec2(17.3, 41.9));
            if (sr.x > 0.986) {
                vec2 center = 0.2 + 0.6 * hash22(sc + vec2(5.7, 83.1));
                float d = length(sf - center);
                float pt = smoothstep(0.16, 0.0, d);
                float twinkle = 0.55 + 0.45 * sin(time * (0.9 + 1.8 * sr.y) + sr.x * 90.0);
                vec3 starCol = mix(vec3(0.84, 0.90, 1.0), vec3(1.0, 0.95, 0.86), sr.y);
                col += starCol * pt * twinkle * skyLike * stars * 0.75;
            }
        }
    }

    // ---- 4. Organic drifting fog / mist (also a whisper of rain-mist during heavy rain)
    float mistAmt = max(fog, rain * 0.22 + storm * 0.18);
    if (mistAmt > 0.008) {
        float dir = wind < -0.05 ? -1.0 : 1.0;
        float speed = (0.022 + 0.030 * abs(wind)) * dir;
        vec2 fp1 = vec2(uv.x * aspect * 1.3 - time * speed, uv.y * 2.0);
        vec2 fp2 = vec2(uv.x * aspect * 2.5 - time * speed * 1.65 + 4.3, uv.y * 3.4 + 1.7);
        float n1 = fbm(fp1);
        float n2 = fbm(fp2);
        float billow = smoothstep(0.20, 0.80, n1 * 0.62 + n2 * 0.38);

        // Fog hugs the mid-to-lower valley and drifts softly through the scene.
        float band = smoothstep(0.0, 0.32, uv.y) * mix(1.0, 0.72, smoothstep(0.58, 1.0, uv.y));
        float fogAlpha = clamp((0.26 + 0.56 * billow) * band * fog
                               + billow * smoothstep(0.05, 0.48, uv.y) * (rain * 0.14 + storm * 0.12),
                               0.0, 0.72);

        // Fog takes on the scene's light (cool twilight slate at night, luminous mist by day).
        vec3 fogNight = vec3(0.15, 0.19, 0.26);
        vec3 fogDay = vec3(0.80, 0.84, 0.88);
        vec3 fogCol = mix(fogNight, fogDay, daylight);
        float goldenFog = exp(-pow((sunElev - 1.5) / 7.0, 2.0)) * (1.0 - 0.5 * cloudCover);
        fogCol = mix(fogCol, vec3(0.88, 0.74, 0.62), goldenFog * 0.35);
        col = mix(col, fogCol, fogAlpha);
    }

    // ---- 5. Distant storm sheet-lightning in upper clouds (smooth, organic, zero halos)
    if (lightning > 0.002) {
        vec2 lp = vec2((uv.x - flashX) * aspect * 0.85, (uv.y - 0.12) * 1.6);
        float radial = exp(-dot(lp, lp) * 2.2);
        float cloudTex = 0.55 + 0.45 * fbm(vec2(uv.x * aspect * 3.0 + flashX * 5.0, uv.y * 4.0));
        float upper = smoothstep(0.65, 0.04, uv.y);
        float flashGlow = lightning * (radial * cloudTex * upper * 0.48 + 0.05);
        col += vec3(0.76, 0.84, 1.0) * flashGlow;
    }

    // ---- 6. Multi-depth photorealistic rain
    if (rain > 0.005) {
        float rAmt = clamp(rain, 0.0, 1.0);
        // Distant drifting rain curtains (sheets sweeping across the landscape).
        float slant = wind * 0.22;
        vec2 cUv = vec2(uv.x * aspect + uv.y * slant, uv.y);
        float curtain = fbm(vec2(cUv.x * 2.2 - time * (0.04 + 0.06 * wind), cUv.y * 0.55 - time * 0.20));
        float curtainMask = smoothstep(0.36, 0.84, curtain) * smoothstep(0.98, 0.12, uv.y);

        // Four delicate, sharp procedural streak planes: fine mist-rain, far, mid, and sparse near.
        float dFine = mix(0.30, 0.80, rAmt);
        float dFar  = mix(0.28, 0.76, rAmt);
        float dMid  = mix(0.22, 0.62, rAmt);
        float dNear = mix(0.08, 0.28, rAmt);

        float fineStreaks = rainLayer(uv, 132.0, 11.0, 1.35, 0.078, 0.54, 7.0, dFine);
        float farStreaks  = rainLayer(uv,  94.0,  9.2, 1.85, 0.062, 0.52, 1.0, dFar);
        float midStreaks  = rainLayer(uv,  58.0,  5.8, 2.60, 0.046, 0.55, 2.0, dMid);
        float nearStreaks = rainLayer(uv,  30.0,  3.2, 3.65, 0.032, 0.58, 3.0, dNear);

        // Modulate density slightly by moving rain gusts so it breathes naturally.
        float gust = 0.76 + 0.40 * curtain;
        float streaks = fineStreaks * 0.34 + farStreaks * 0.48 + midStreaks * 0.62 + nearStreaks * 0.46;
        streaks = clamp(streaks * gust * (0.55 + 0.65 * rAmt), 0.0, 0.92);

        // Scene-aware rain lighting: transparent water catches nearby lamps & bright
        // reflections while staying delicate, cool steel-blue over dark shadows.
        float localL = luma(col);
        vec3 baseRain = mix(vec3(0.56, 0.64, 0.76), vec3(0.88, 0.91, 0.96), daylight);
        vec3 warmBounce = col * 1.28 + vec3(0.18, 0.19, 0.22);
        vec3 litRain = mix(baseRain * 0.76, max(baseRain, warmBounce), smoothstep(0.05, 0.65, localL));
        litRain += vec3(0.60, 0.72, 0.95) * lightning * 0.85;

        // Atmospheric rain sheet veil + fine glistening streaks.
        col = mix(col, baseRain * mix(0.36, 0.82, daylight), curtainMask * rAmt * 0.11);
        col = mix(col, litRain, streaks * (0.34 + 0.24 * rAmt));
    }

    // ---- 7. Multi-depth soft-bokeh snow
    if (snow > 0.005) {
        float sAmt = clamp(snow, 0.0, 1.0);
        float sDust = snowLayer(uv, 72.0, 0.048, 0.10, 0.15, 8.0, mix(0.24, 0.68, sAmt));
        float sFar  = snowLayer(uv, 44.0, 0.072, 0.15, 0.15, 4.0, mix(0.22, 0.64, sAmt));
        float sMid  = snowLayer(uv, 22.0, 0.120, 0.24, 0.17, 5.0, mix(0.15, 0.48, sAmt));
        float sNear = snowLayer(uv, 10.0, 0.190, 0.30, 0.21, 6.0, mix(0.06, 0.20, sAmt));

        float flakes = clamp(sDust * 0.38 + sFar * 0.50 + sMid * 0.72 + sNear * 0.38, 0.0, 0.94);
        vec3 snowCol = mix(vec3(0.78, 0.84, 0.93), vec3(0.99, 0.99, 1.0), daylight);
        snowCol = mix(snowCol, min(vec3(1.0), col * 0.45 + snowCol * 0.70), smoothstep(0.35, 0.85, luma(col)) * 0.5);
        col = mix(col, snowCol, flakes * (0.44 + 0.40 * sAmt));
    }

    fragColor = vec4(clamp(col, 0.0, 1.0), 1.0) * qt_Opacity;
}
