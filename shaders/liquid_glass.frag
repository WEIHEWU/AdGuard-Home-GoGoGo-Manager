#version 320 es
// AdGuard-Home-GoGoGo Liquid Glass Fragment Shader (Flutter 3.47+ Impeller ImageFilter.shader)
// Optical pipeline:
//   1. Lens magnification around capsule center (subtle for resting bar, boosted for active lens)
//   2. Rounded-rect SDF gradient + edge convex refraction (clear center, curved bevel)
//   3. Restrained RGB chromatic dispersion + 5-tap micro-blur (~1.2px) + directional specular rim
// Zero idle overhead: only evaluated when Flutter paints the glass surface.

#include <flutter/runtime_effect.glsl>

// Required first uniform for ImageFilter.shader (populated by Impeller engine in physical px).
uniform vec2 u_size;
uniform sampler2D u_texture;

// Widget global/local bounding box in physical px: (x, y, width, height)
uniform float u_rect_x;
uniform float u_rect_y;
uniform float u_rect_w;
uniform float u_rect_h;

// Geometry & optical parameters (all px values already scaled by devicePixelRatio)
uniform float u_radius;        // corner radius in physical px
uniform float u_strength;      // edge refraction strength in physical px
uniform float u_chroma;        // subtle RGB dispersion offset in physical px
uniform float u_blur;          // 5-tap micro-blur radius in physical px (<= 2.0 to stay clear)
uniform float u_band;          // bevel refraction band thickness in physical px
uniform float u_magnify;       // lens magnification factor (1.0 = none, ~1.20 = active lens)
uniform float u_edge_width;    // crisp rim highlight stroke width in physical px
uniform float u_edge_opacity;  // rim highlight intensity (0..1)
uniform float u_dark;          // 0.0 = light theme, 1.0 = dark theme
uniform float u_tint_r;        // subtle surface tint RGB + alpha
uniform float u_tint_g;
uniform float u_tint_b;
uniform float u_tint_a;

out vec4 frag_color;

float sdRoundedBox(vec2 p, vec2 b, float r) {
  float rr = min(r, min(b.x, b.y));
  vec2 q = abs(p) - b + rr;
  return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - rr;
}

vec3 sampleChromatic(vec2 px, vec2 ca, vec2 invSize) {
  vec2 uv = px * invSize;
  vec2 off = ca * invSize;
  vec2 uvR = clamp(uv + off, vec2(0.001), vec2(0.999));
  vec2 uvG = clamp(uv, vec2(0.001), vec2(0.999));
  vec2 uvB = clamp(uv - off, vec2(0.001), vec2(0.999));
  float r = texture(u_texture, uvR).r;
  float g = texture(u_texture, uvG).g;
  float b = texture(u_texture, uvB).b;
  return vec3(r, g, b);
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  vec2 safeSize = max(u_size, vec2(1.0));
  vec2 invSize = 1.0 / safeSize;

  // Automatically adapt whether Impeller cropped the backdrop to the clipped widget bounds
  // or passed the full viewport layer snapshot.
  bool isLocalTexture =
      abs(safeSize.x - u_rect_w) < 8.0 && abs(safeSize.y - u_rect_h) < 8.0;
  vec2 boxHalf = isLocalTexture
      ? (safeSize * 0.5)
      : (max(vec2(u_rect_w, u_rect_h), vec2(2.0)) * 0.5);
  vec2 boxCenter = isLocalTexture
      ? (safeSize * 0.5)
      : (vec2(u_rect_x, u_rect_y) + boxHalf);

  vec2 localP = p - boxCenter;
  float d = sdRoundedBox(localP, boxHalf, u_radius);

  // Outside SDF margin: pass through backdrop untouched.
  if (d > 2.0) {
    frag_color = texture(u_texture, clamp(p * invSize, vec2(0.0), vec2(1.0)));
    return;
  }

  // Central-difference SDF gradient pointing outward toward the bevel edge.
  float eps = 1.5;
  float gx = sdRoundedBox(localP + vec2(eps, 0.0), boxHalf, u_radius) -
             sdRoundedBox(localP - vec2(eps, 0.0), boxHalf, u_radius);
  float gy = sdRoundedBox(localP + vec2(0.0, eps), boxHalf, u_radius) -
             sdRoundedBox(localP - vec2(0.0, eps), boxHalf, u_radius);
  vec2 g = normalize(vec2(gx, gy) + vec2(1e-5));

  // 1. Magnification (shrinks sampling offset toward lens center)
  vec2 q = p;
  if (u_magnify > 1.001) {
    q = boxCenter + (p - boxCenter) / u_magnify;
  }

  // 2. Convex edge refraction (flat center, steeper curve near rim)
  float t = clamp(-d / max(u_band, 1.0), 0.0, 1.0);
  float k = pow(1.0 - pow(t, 0.32), 2.0);
  vec2 refr = -g * k * u_strength;
  vec2 ca = -g * k * u_chroma;

  // 3. 5-tap cross micro-blur + RGB chromatic dispersion
  vec2 bp = q + refr;
  float bs = max(u_blur, 0.0);
  vec3 col = sampleChromatic(bp, ca, invSize);
  if (bs > 0.05) {
    col += sampleChromatic(bp + vec2(bs, 0.0), ca, invSize);
    col += sampleChromatic(bp - vec2(bs, 0.0), ca, invSize);
    col += sampleChromatic(bp + vec2(0.0, bs), ca, invSize);
    col += sampleChromatic(bp - vec2(0.0, bs), ca, invSize);
    col *= 0.2;
  }

  // Subtle adaptive glass body & top-down sheen (restrained for light & dark modes)
  float topSheen = smoothstep(boxHalf.y * 0.45, -boxHalf.y * 1.05, localP.y);
  if (u_dark > 0.5) {
    col = col * 0.94 + vec3(0.025, 0.032, 0.048);
    col += topSheen * vec3(0.055, 0.065, 0.085);
  } else {
    col = col * 1.02 + vec3(0.02, 0.025, 0.032);
    col += topSheen * vec3(0.06, 0.065, 0.075);
  }

  // Blend caller's subtle surface tint
  col = mix(col, vec3(u_tint_r, u_tint_g, u_tint_b), clamp(u_tint_a, 0.0, 0.85));

  // Directional specular rim lighting (top-left primary light + soft bottom-right bounce)
  vec2 lightDir = normalize(vec2(-0.62, -0.78));
  float rimBand = 1.0 - smoothstep(0.0, max(u_edge_width * 4.5, 4.0), -d);
  float primarySpec = pow(max(dot(g, lightDir), 0.0), 2.0);
  float bounceSpec = pow(max(dot(g, -lightDir), 0.0), 3.0) * 0.45;
  float specScale = mix(0.28, 0.36, u_dark) * u_edge_opacity;
  col += vec3(1.0) * rimBand * (primarySpec + bounceSpec) * specScale;

  // Crisp 1-1.5px bright outer edge line
  float edgeLine = 1.0 - smoothstep(0.0, max(u_edge_width, 0.75), abs(d));
  vec3 edgeColor = mix(vec3(1.0), vec3(0.92, 0.96, 1.0), u_dark);
  col = mix(col, edgeColor, edgeLine * u_edge_opacity * mix(0.65, 0.55, u_dark));

  // Smooth anti-aliased alpha at outer border
  float inside = 1.0 - smoothstep(-0.75, 0.75, d);
  vec4 basePx = texture(u_texture, clamp(p * invSize, vec2(0.0), vec2(1.0)));
  vec3 finalRgb = mix(basePx.rgb, col, max(inside, edgeLine * u_edge_opacity * 0.5));
  frag_color = vec4(finalRgb, 1.0);
}
