#version 460 core

// Page curl: the turning page wraps around a cylinder whose axis lies on the
// fold line. Everything is in logical pixels of the page rect.
//
//   uOrigin  a point on the fold line (the cylinder's contact line)
//   uDir     unit vector pointing from the fold toward the lifted edge
//   uRadius  cylinder radius
//
// For a fragment p at signed distance d from the fold (along uDir):
//   d > r       → only the page underneath shows, shaded by the curl
//   0 <= d <= r → two cylinder surfaces project here: the page's front,
//                 rising (arc r·θ), and its back, rolling over the top
//                 (arc r·(π−θ)); the top one wins wherever it exists
//   d < 0       → the flat front of the turning page, unless the part that
//                 has rolled all the way over lies on top of it
//
// The backside shows the front texture mirrored (it is the same sheet seen
// from behind) washed toward the paper colour, like thin real paper.

#include <flutter/runtime_effect.glsl>

precision highp float;

uniform vec2 uSize;
uniform vec2 uOrigin;
uniform vec2 uDir;
uniform float uRadius;
uniform vec4 uPaper;
uniform float uShadow;
uniform float uDark;

uniform sampler2D uFront;
uniform sampler2D uUnder;

out vec4 fragColor;

const float PI = 3.14159265359;

vec4 front(vec2 q) { return texture(uFront, q / uSize); }
vec4 under(vec2 q) { return texture(uUnder, q / uSize); }

// Anti-aliased coverage of the page rect at source point q (1 inside, 0
// outside, a one-pixel ramp at the edge).
float cover(vec2 q) {
  vec2 e = min(q, uSize - q);
  return clamp(min(e.x, e.y) + 0.5, 0.0, 1.0);
}

vec3 backside(vec2 q, float light) {
  vec3 c = front(q).rgb;
  // Show-through: a faint mirrored ghost of the printed side. Light ink on
  // dark paper survives a wash far better than dark on light, so the dark
  // themes wash harder and lift the sheet a touch so it reads as paper
  // catching the light instead of vanishing into the page beneath.
  vec3 paper = uPaper.rgb;
  vec3 b = mix(c, paper, mix(0.86, 0.95, uDark));
  b = mix(b, vec3(1.0), 0.06 * uDark);
  return b * light;
}

void main() {
  vec2 p = FlutterFragCoord().xy;
  float r = max(uRadius, 1.0);
  float d = dot(p - uOrigin, uDir);
  vec2 foot = p - uDir * d;

  vec3 col;

  // Layer 0: what lies flat at p.
  if (d < 0.0) {
    col = front(p).rgb;
    // Soft occlusion where the rolled-over sheet hovers just above.
    float occ = exp(d / (r * 0.9));
    col *= 1.0 - uShadow * 0.18 * occ;
  } else {
    col = under(p).rgb;
    // Shadow cast by the curl onto the revealed page; strongest under the
    // cylinder, fading away from it.
    float s = d <= r ? 1.0 : exp(-(d - r) / (r * 1.6 + 8.0));
    col *= 1.0 - uShadow * 0.42 * s;
  }

  if (d >= 0.0 && d <= r) {
    float theta = asin(clamp(d / r, 0.0, 1.0));

    // Layer 1: the front of the sheet, rising up the near side of the
    // cylinder. It turns away from the light as it steepens.
    vec2 qUnder = foot + uDir * (r * theta);
    float cu = cover(qUnder);
    if (cu > 0.0) {
      float light = mix(1.0, mix(0.72, 0.85, uDark), pow(sin(theta), 1.6));
      col = mix(col, front(qUnder).rgb * light, cu);
    }

    // Layer 2: the back of the sheet, coming over the top of the cylinder.
    vec2 qTop = foot + uDir * (r * (PI - theta));
    float ct = cover(qTop);
    if (ct > 0.0) {
      // Brightest at the crest (facing up), dimmer toward the rim.
      float light = mix(0.8, 1.02, cos(theta));
      vec3 sheet = backside(qTop, light);
      // The curl's outer edge catches light — what separates the sheet from
      // a dark page beneath it.
      float rim = smoothstep(0.82, 1.0, sin(theta));
      sheet += vec3(rim * mix(0.03, 0.1, uDark));
      col = mix(col, sheet, ct);
    }
  } else if (d < 0.0) {
    // Layer 2 on the flat side: sheet that has rolled fully over, lying
    // face-down on top of the turning page's own front.
    vec2 qFlat = foot + uDir * (PI * r - d);
    float cf = cover(qFlat);
    if (cf > 0.0) {
      // A gentle gradient away from the fold reads as the sheet settling.
      float light = mix(1.0, 0.94, exp(d / (r * 1.4)));
      col = mix(col, backside(qFlat, light), cf);
    }
  }

  fragColor = vec4(col, 1.0);
}
