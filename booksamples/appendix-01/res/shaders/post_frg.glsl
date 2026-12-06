#version 450

layout (constant_id = 0) const uint USE_FXAA = 0;

const float SPAN_MAX = 8.0;
const float REDUCE_MIN = 1.0 / 128.0;
const float REDUCE_MUL = 1.0 / 32.0;
const float EXPOSURE = 1.0;

layout (location = 0) in vec2 inTextCoord;
layout (location = 0) out vec4 outFragColor;

layout (set = 0, binding = 0) uniform sampler2D inputTexture;

vec3 toneMap(vec3 x) {
    const float a = 2.51, b = 0.03, c = 2.43, d = 0.59, e = 0.14;
    return clamp((x * (a * x + b)) / (x * (c * x + d) + e), 0.0, 1.0);
}

vec3 linearToSrgb(vec3 c) {
    c = clamp(c, 0.0, 1.0);
    vec3 lo = c * 12.92;
    vec3 hi = 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055;
    return mix(hi, lo, lessThanEqual(c, vec3(0.0031308)));
}

vec4 fetch(sampler2D tex, vec2 uv) {
    vec4 c = texture(tex, uv);
    return vec4(linearToSrgb(toneMap(c.rgb * EXPOSURE)), c.a);
}

vec4 fxaa(sampler2D tex, vec2 uv) {
    vec2 u_texel = 1.0 / vec2(textureSize(tex, 0));

    vec3 rgbCC = fetch(tex, uv).rgb;
    vec3 rgb00 = fetch(tex, uv + vec2(-0.5, -0.5) * u_texel).rgb;
    vec3 rgb10 = fetch(tex, uv + vec2(+0.5, -0.5) * u_texel).rgb;
    vec3 rgb01 = fetch(tex, uv + vec2(-0.5, +0.5) * u_texel).rgb;
    vec3 rgb11 = fetch(tex, uv + vec2(+0.5, +0.5) * u_texel).rgb;

    const vec3 luma = vec3(0.299, 0.587, 0.114);
    float lumaCC = dot(rgbCC, luma);
    float luma00 = dot(rgb00, luma);
    float luma10 = dot(rgb10, luma);
    float luma01 = dot(rgb01, luma);
    float luma11 = dot(rgb11, luma);

    vec2 dir = vec2((luma01 + luma11) - (luma00 + luma10),
                    (luma00 + luma01) - (luma10 + luma11));
    float dirReduce = max((luma00 + luma10 + luma01 + luma11) * REDUCE_MUL, REDUCE_MIN);
    float rcpDir = 1.0 / (min(abs(dir.x), abs(dir.y)) + dirReduce);
    dir = clamp(dir * rcpDir, -SPAN_MAX, SPAN_MAX) * u_texel;

    vec4 A = 0.5 * (fetch(tex, uv - dir * (1.0 / 6.0)) +
                    fetch(tex, uv + dir * (1.0 / 6.0)));
    vec4 B = A * 0.5 + 0.25 * (fetch(tex, uv - dir * 0.5) +
                               fetch(tex, uv + dir * 0.5));

    float lumaMin = min(lumaCC, min(min(luma00, luma10), min(luma01, luma11)));
    float lumaMax = max(lumaCC, max(max(luma00, luma10), max(luma01, luma11)));
    float lumaB = dot(B.rgb, luma);
    return ((lumaB < lumaMin) || (lumaB > lumaMax)) ? A : B;
}

void main() {
    if (USE_FXAA == 0u) {
        outFragColor = fetch(inputTexture, inTextCoord);
    } else {
        outFragColor = fxaa(inputTexture, inTextCoord);
    }
}