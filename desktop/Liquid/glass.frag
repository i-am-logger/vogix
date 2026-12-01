#version 440
// The Liquid lens (VDL3): the wallpaper under the glass, bent toward the rim
// as a thick lens bends it, softened, lifted and tinted, with a rim of a set width
// along every edge of the shape. The shape is a rounded box, or a rounded
// ring when a cutout is set (the frame around the window area).

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;          // the glass, in pixels
    vec2 origin;        // its top-left on the screen, in pixels
    vec2 screen;        // the screen, in pixels
    float radius;       // the outer corners
    vec4 cutout;        // the hole, in the glass's pixels; zero width for none
    float cutoutRadius; // the hole's corners
    float bend;         // how far in from the rim the lens bends, in pixels
    vec4 tint;
    vec4 rim;
    float rimWidth;     // the rim, in pixels; 0 draws none
};
layout(binding = 1) uniform sampler2D wallpaper;

float roundedBox(vec2 point, vec2 halfSize, float corner) {
    vec2 q = abs(point) - halfSize + corner;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - corner;
}

// Signed distance to the glass's edge: negative inside.
float shape(vec2 point) {
    float outer = roundedBox(point - size * 0.5, size * 0.5, radius);
    if (cutout.z <= 0.0)
        return outer;
    float hole = roundedBox(point - (cutout.xy + cutout.zw * 0.5), cutout.zw * 0.5, cutoutRadius);
    return max(outer, -hole);
}

vec3 softened(vec2 uv) {
    vec2 step = 3.0 / screen;
    vec3 sum = texture(wallpaper, uv).rgb * 0.4;
    sum += texture(wallpaper, uv + vec2(step.x, 0.0)).rgb * 0.15;
    sum += texture(wallpaper, uv - vec2(step.x, 0.0)).rgb * 0.15;
    sum += texture(wallpaper, uv + vec2(0.0, step.y)).rgb * 0.15;
    sum += texture(wallpaper, uv - vec2(0.0, step.y)).rgb * 0.15;
    return sum;
}

void main() {
    vec2 point = qt_TexCoord0 * size;
    float distance = shape(point);
    float coverage = clamp(0.5 - distance, 0.0, 1.0);
    if (coverage <= 0.0) {
        fragColor = vec4(0.0);
        return;
    }
    vec2 across = vec2(1.0, 0.0);
    vec2 outward = normalize(vec2(shape(point + across.xy) - shape(point - across.xy),
                                  shape(point + across.yx) - shape(point - across.yx)) + 1e-6);
    float depth = clamp(-distance / bend, 0.0, 1.0);
    float pull = bend * (1.0 - depth) * (1.0 - depth);
    vec2 uv = clamp((origin + point - outward * pull) / screen, 0.0, 1.0);
    vec3 color = softened(uv);
    float luma = dot(color, vec3(0.2126, 0.7152, 0.0722));
    color = mix(vec3(luma), color, 1.5) * 1.06;
    color = mix(color, tint.rgb, tint.a);
    float edge = rimWidth > 0.0 ? 1.0 - clamp(-distance / rimWidth, 0.0, 1.0) : 0.0;
    color = mix(color, rim.rgb, rim.a * edge);
    fragColor = vec4(color * coverage, coverage) * qt_Opacity;
}
