/** @resolution */
uniform vec2 u_resolution;

/**
 * @label Base
 * @color
 * @default #14101C
 */
uniform vec3 u_base;

/**
 * @label Dot
 * @color
 * @default #A79FC0
 */
uniform vec3 u_dot;

/**
 * @label Glow
 * @color
 * @default #F26D5B
 */
uniform vec3 u_glow;

/**
 * @label Mint
 * @color
 * @default #7FD9A6
 */
uniform vec3 u_mint;

/**
 * @label Spacing
 * @default 20
 * @range 8, 60
 */
uniform float u_spacing;

void main() {
  vec2 uv = gl_FragCoord.xy / u_resolution;
  vec3 col = u_base;
  float g1 = exp(-pow((uv.x - 0.86) * 2.1, 2.0) - pow((uv.y - 0.10) * 2.2, 2.0));
  float g2 = exp(-pow((uv.x - 0.10) * 2.2, 2.0) - pow((uv.y - 0.34) * 2.4, 2.0));
  float g3 = exp(-pow((uv.x - 0.55) * 2.4, 2.0) - pow((uv.y - 1.02) * 2.0, 2.0));
  col = mix(col, u_glow * 0.85, g1 * 0.16);
  col = mix(col, u_mint * 0.8, g2 * 0.10);
  col = mix(col, u_glow * 0.7, g3 * 0.10);
  vec2 cell = abs(fract(gl_FragCoord.xy / u_spacing) - 0.5);
  float d = smoothstep(0.11, 0.0, length(cell));
  col = mix(col, u_dot, d * 0.07);
  float v = smoothstep(1.20, 0.30, length((uv - vec2(0.5, 0.44)) * vec2(1.10, 0.95)));
  col *= mix(0.62, 1.0, v);
  gl_FragColor = vec4(col, 1.0);
}
