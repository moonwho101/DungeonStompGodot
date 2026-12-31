# Dungeon Stomp Copyright © 2001-2027 Mark Longo. All rights reserved.

class_name SpaceSky
extends Node
## Mystical deep-space backdrop for the dungeon floating in the ether.
## The expensive parts (domain-warped nebula, dust lanes, ringed planet, moon, galaxy) are baked
## once into an equirectangular panorama by a SubViewport; the per-frame sky shader only samples
## it and adds resolution-independent twinkling stars, the ether star and the odd shooting star.

# Linear-space colours throughout; the bake stores sRGB-encoded 8-bit values for smooth gradients.
const BAKE_SHADER := """
shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform vec3 sun_dir;
uniform vec3 band_normal;
uniform vec3 planet_dir;
uniform float planet_radius;
uniform vec3 planet_axis;
uniform vec3 moon_dir;
uniform float moon_radius;
uniform vec3 galaxy_dir;
uniform vec2 tex_size;
// Tweakables (set from the SpaceSky constants below).
uniform float nebula_amount = 1.0;
uniform float nebula_scale = 3.2;
uniform float nebula_warp = 3.2;
uniform float band_width = 0.24;
uniform float dust_lanes = 0.88;
uniform vec3 nebula_violet = vec3(0.085, 0.022, 0.20);
uniform vec3 nebula_magenta = vec3(0.21, 0.018, 0.12);
uniform vec3 nebula_teal = vec3(0.0, 0.12, 0.15);
uniform vec3 nebula_gold = vec3(0.34, 0.18, 0.06);
uniform bool show_planet = true;
uniform vec3 planet_color_a = vec3(0.035, 0.085, 0.14);
uniform vec3 planet_color_b = vec3(0.17, 0.09, 0.30);
uniform vec3 planet_atmosphere = vec3(0.06, 0.32, 0.42);
uniform bool show_moon = true;
uniform bool show_galaxy = true;
uniform float galaxy_size = 0.1;
uniform float galaxy_brightness = 1.0;

float hash13(vec3 p3) {
	p3 = fract(p3 * 0.1031);
	p3 += dot(p3, p3.zyx + 31.32);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	vec3 u = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	float a = hash13(i);
	float b = hash13(i + vec3(1.0, 0.0, 0.0));
	float c = hash13(i + vec3(0.0, 1.0, 0.0));
	float d = hash13(i + vec3(1.0, 1.0, 0.0));
	float e = hash13(i + vec3(0.0, 0.0, 1.0));
	float f2 = hash13(i + vec3(1.0, 0.0, 1.0));
	float g = hash13(i + vec3(0.0, 1.0, 1.0));
	float h = hash13(i + vec3(1.0, 1.0, 1.0));
	return mix(mix(mix(a, b, u.x), mix(c, d, u.x), u.y), mix(mix(e, f2, u.x), mix(g, h, u.x), u.y), u.z);
}

const mat3 ROT = mat3(vec3(0.00, 0.80, 0.60), vec3(-0.80, 0.36, -0.48), vec3(-0.60, -0.48, 0.64));

float fbm(vec3 p, int octaves) {
	float s = 0.0;
	float a = 0.5;
	float n = 0.0;
	for (int i = 0; i < octaves; i++) {
		s += a * vnoise(p);
		n += a;
		p = ROT * p * 2.03;
		a *= 0.5;
	}
	return s / n;
}

vec3 space_background(vec3 d) {
	float bh = dot(d, band_normal);
	vec3 q = d * 2.0;
	vec3 warp = vec3(fbm(q + vec3(1.7, 9.2, 3.1), 4), fbm(q + vec3(8.3, 2.8, 5.5), 4), fbm(q + vec3(4.1, 6.6, 1.3), 4)) - 0.5;
	vec3 r = d * nebula_scale + warp * nebula_warp;
	float n1 = fbm(r, 6);
	float n2 = fbm(r * 2.3 + vec3(13.0), 5);
	float hue = fbm(d * 1.3 + warp + vec3(20.0), 3);
	float width = band_width + 0.28 * (fbm(d * 1.8 + vec3(3.0), 3) - 0.5) + 0.12 * (n1 - 0.5);
	float band = exp(-pow(bh / width, 2.0));
	float core = exp(-pow(bh / (width * 0.35), 2.0));

	vec3 col = vec3(0.0022, 0.0018, 0.0065) + vec3(0.006, 0.004, 0.016) * band;

	float clouds = smoothstep(0.40, 0.72, n1);
	float wisps = smoothstep(0.42, 0.78, n2);
	float scatter = smoothstep(0.52, 0.76, fbm(r * 0.7 + vec3(40.0), 4));
	vec3 violet = nebula_violet;
	vec3 magenta = nebula_magenta;
	vec3 teal = nebula_teal;
	vec3 gold = nebula_gold;
	vec3 neb = mix(violet, magenta, smoothstep(0.42, 0.62, hue));
	neb = mix(neb, teal, smoothstep(0.48, 0.72, n2 + (hue - 0.5) * 1.5) * 0.85);
	float amount = band * (0.2 + 1.3 * clouds) + scatter * clouds * 0.75;
	vec3 glow = neb * amount * (0.45 + 1.1 * wisps);
	glow += teal * scatter * wisps * 0.55 * (1.0 - band);
	glow += gold * core * smoothstep(0.38, 0.8, n1) * 1.1;
	glow += vec3(0.04, 0.034, 0.05) * band * smoothstep(0.35, 0.9, n2);
	col += glow * nebula_amount;
	float dust = smoothstep(0.47, 0.66, fbm(r * 1.7 + vec3(7.0), 5)) * band;
	col *= 1.0 - dust_lanes * dust;
	return col;
}

vec3 add_galaxy(vec3 col, vec3 d) {
	if (dot(d, galaxy_dir) < 0.9) {
		return col;
	}
	vec3 t = normalize(cross(galaxy_dir, vec3(0.2, 1.0, 0.1)));
	vec3 b = cross(galaxy_dir, t);
	vec2 p = vec2(dot(d, t), dot(d, b)) / galaxy_size;
	float ca = cos(0.6);
	float sa = sin(0.6);
	p = mat2(vec2(ca, sa), vec2(-sa, ca)) * p;
	p.y /= 0.42;
	float r = length(p);
	float a = atan(p.y, p.x);
	float arms = pow(0.5 + 0.5 * cos(2.0 * (a - 2.8 * log(r + 0.04))), 2.0);
	float disk = exp(-r * 3.0);
	float bulge = exp(-r * r * 55.0);
	float clump = fbm(vec3(p * 7.0, 1.0), 3);
	vec3 g = vec3(0.40, 0.36, 0.75) * disk * arms * (0.4 + clump) * 0.5;
	g += vec3(0.22, 0.10, 0.35) * disk * 0.12;
	g += vec3(1.0, 0.78, 0.52) * bulge * 0.7;
	return col + g * galaxy_brightness;
}

float ring_density(float rr) {
	if (rr < 1.35 || rr > 2.45) {
		return 0.0;
	}
	float bands = fbm(vec3(rr * 17.0, 0.5, 0.5), 4);
	float a = smoothstep(1.35, 1.48, rr) * smoothstep(2.45, 2.25, rr);
	a *= 0.2 + 0.8 * smoothstep(0.32, 0.68, bands);
	a *= 1.0 - 0.92 * smoothstep(1.84, 1.87, rr) * smoothstep(1.97, 1.94, rr);
	return a;
}

// Orthographic sphere shading is plenty for discs a few degrees across.
vec3 sphere_normal(vec3 d, vec3 c, float r, out float x) {
	vec3 q = d * dot(d, c) - c;
	x = length(q) / r;
	float z = sqrt(max(1.0 - x * x, 0.0));
	return normalize(q / r - c * z);
}

vec3 add_planet(vec3 col, vec3 d, float texel) {
	vec3 c = planet_dir;
	float rp = sin(planet_radius);
	float x;
	vec3 n = sphere_normal(d, c, rp, x);
	float t_sphere = dot(d, c) - rp * sqrt(max(1.0 - x * x, 0.0));
	float cover = clamp((1.0 - x) * planet_radius / texel + 0.5, 0.0, 1.0);
	if (dot(d, c) < 0.0) {
		cover = 0.0;
	}

	// Teal atmosphere glow on the lit side, drawn behind the disc.
	vec3 q = normalize(d * dot(d, c) - c + vec3(1e-6));
	float lit_side = smoothstep(-0.35, 0.6, dot(q, sun_dir));
	if (x > 1.0 && dot(d, c) > 0.0) {
		col += planet_atmosphere * exp(-(x - 1.0) * 14.0) * lit_side * 0.55;
		col += vec3(0.08, 0.04, 0.18) * exp(-(x - 1.0) * 4.0) * 0.12;
	}

	if (cover > 0.0) {
		float ndl = dot(n, sun_dir);
		float lat = dot(n, planet_axis);
		float swirl = fbm(n * 3.5 + vec3(0.0, lat * 5.0, 0.0), 5);
		float bands = 0.5 + 0.5 * sin(lat * 24.0 + swirl * 7.0);
		vec3 surf = mix(planet_color_a, planet_color_b, bands);
		surf = mix(surf, vec3(0.36, 0.26, 0.20), smoothstep(0.6, 0.82, swirl) * 0.55);
		float diff = smoothstep(-0.08, 0.55, ndl);
		// Rings cast a shadow onto the planet.
		float al = dot(sun_dir, planet_axis);
		if (abs(al) > 1e-3) {
			float ts = dot(-n * rp, planet_axis) / al;
			if (ts > 0.0) {
				float rr = length(n * rp + sun_dir * ts) / rp;
				diff *= 1.0 - 0.8 * ring_density(rr);
			}
		}
		vec3 pc = surf * diff;
		float fres = pow(1.0 - clamp(dot(n, -d), 0.0, 1.0), 2.5);
		pc += vec3(0.08, 0.45, 0.55) * fres * smoothstep(-0.25, 0.4, ndl) * 0.7;
		pc += vec3(0.025, 0.004, 0.05) * (1.0 - diff);
		col = mix(col, pc, cover);
	}

	float denom = dot(d, planet_axis);
	if (abs(denom) > 1e-4) {
		float tr = dot(c, planet_axis) / denom;
		if (tr > 0.0) {
			vec3 p = d * tr;
			float rr = length(p - c) / rp;
			float a = ring_density(rr);
			if (a > 0.0) {
				vec3 oc = p - c;
				float bb = dot(oc, sun_dir);
				float disc = bb * bb - (dot(oc, oc) - rp * rp);
				float shadow = (disc > 0.0 && bb < 0.0) ? 0.12 : 1.0;
				float tone = fbm(vec3(rr * 40.0, 2.0, 2.0), 2);
				vec3 rc = mix(vec3(0.40, 0.32, 0.62), vec3(0.62, 0.48, 0.38), tone);
				rc *= (0.35 + 0.65 * abs(dot(planet_axis, sun_dir))) * shadow * 0.5;
				float behind = (cover > 0.0 && tr > t_sphere) ? 1.0 - cover : 1.0;
				col = mix(col, rc, a * 0.85 * behind);
			}
		}
	}
	return col;
}

vec3 add_moon(vec3 col, vec3 d, float texel) {
	if (dot(d, moon_dir) < 0.0) {
		return col;
	}
	float rm = sin(moon_radius);
	float x;
	vec3 n = sphere_normal(d, moon_dir, rm, x);
	float cover = clamp((1.0 - x) * moon_radius / texel + 0.5, 0.0, 1.0);
	if (x > 1.0) {
		vec3 q = normalize(d * dot(d, moon_dir) - moon_dir + vec3(1e-6));
		col += vec3(0.2, 0.12, 0.35) * exp(-(x - 1.0) * 10.0) * smoothstep(-0.2, 0.7, dot(q, sun_dir)) * 0.18;
	}
	if (cover <= 0.0) {
		return col;
	}
	float m = fbm(n * 5.0 + vec3(31.0), 5);
	float craters = smoothstep(0.55, 0.62, fbm(n * 11.0 + vec3(5.0), 3));
	vec3 surf = mix(vec3(0.20, 0.18, 0.26), vec3(0.42, 0.40, 0.48), m) * (1.0 - 0.35 * craters);
	float diff = smoothstep(-0.02, 0.25, dot(n, sun_dir));
	return mix(col, surf * diff + vec3(0.012, 0.008, 0.02), cover);
}

vec3 linear_to_srgb(vec3 c) {
	c = max(c, vec3(0.0));
	return mix(c * 12.92, 1.055 * pow(c, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), c));
}

void fragment() {
	float lon = (UV.x - 0.5) * TAU;
	float lat = (0.5 - UV.y) * PI;
	vec3 d = vec3(cos(lat) * sin(lon), sin(lat), -cos(lat) * cos(lon));
	float texel = TAU / tex_size.x;
	vec3 col = space_background(d);
	// Faint unresolved star dust, thinned towards the poles where texels bunch up.
	float s = hash13(vec3(floor(FRAGCOORD.xy), 7.0));
	float band = exp(-pow(dot(d, band_normal) / 0.3, 2.0));
	col += vec3(0.5, 0.48, 0.6) * pow(s, 600.0) * (0.2 + 0.8 * band) * cos(lat);
	if (show_galaxy) {
		col = add_galaxy(col, d);
	}
	if (show_planet) {
		col = add_planet(col, d, texel);
	}
	if (show_moon) {
		col = add_moon(col, d, texel);
	}
	vec3 enc = linear_to_srgb(col);
	enc += (hash13(vec3(FRAGCOORD.xy, 3.0)) - 0.5) / 255.0;
	COLOR = vec4(enc, 1.0);
}
"""

const SKY_SHADER := """
shader_type sky;

uniform sampler2D panorama : filter_linear, repeat_disable, hint_default_black;
uniform float nebula_energy = 0.8;
uniform float star_energy = 1.0;
uniform bool meteors = true;
uniform float star_density = 1.0;
uniform float star_size = 0.0008; // radians, about one Quest 3 / 1080p desktop pixel
uniform float twinkle_amount = 0.28;
uniform float twinkle_speed = 1.0;
uniform float sun_star_energy = 1.0;
uniform float meteor_interval = 11.0;
uniform float meteor_energy = 1.0;
// The Compatibility renderer writes sky colour without the linear->sRGB conversion.
uniform bool output_srgb = false;
uniform vec3 sun_dir;
uniform vec3 band_normal;
uniform vec3 planet_dir;
uniform float planet_radius;
uniform vec3 moon_dir;
uniform float moon_radius;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

vec3 sample_panorama(vec3 d) {
	vec2 uv = vec2(atan(d.x, -d.z) / TAU + 0.5, 0.5 - asin(clamp(d.y, -1.0, 1.0)) / PI);
	return srgb_to_linear(textureLod(panorama, uv, 0.0).rgb) * nebula_energy;
}

uvec3 pcg3d(uvec3 v) {
	v = v * 1664525u + 1013904223u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	v ^= v >> 16u;
	v.x += v.y * v.z;
	v.y += v.z * v.x;
	v.z += v.x * v.y;
	return v;
}

vec3 hash3(uvec3 k) {
	return vec3(pcg3d(k)) * (1.0 / 4294967295.0);
}

// Equi-angular cube mapping keeps star cells roughly the same angular size everywhere.
vec2 cube_coords(vec3 d, out uint face) {
	vec3 a = abs(d);
	vec2 uv;
	if (a.x >= a.y && a.x >= a.z) {
		face = d.x > 0.0 ? 0u : 1u;
		uv = d.zy / a.x;
	} else if (a.y >= a.z) {
		face = d.y > 0.0 ? 2u : 3u;
		uv = d.xz / a.y;
	} else {
		face = d.z > 0.0 ? 4u : 5u;
		uv = d.xy / a.z;
	}
	return atan(uv) * (2.0 / PI) + 0.5;
}

vec3 star_tint(float t) {
	vec3 c = mix(vec3(1.0, 0.68, 0.42), vec3(1.0, 0.94, 0.86), smoothstep(0.0, 0.3, t));
	c = mix(c, vec3(0.72, 0.83, 1.0), smoothstep(0.35, 0.85, t));
	if (t > 0.9) {
		c = mix(vec3(0.55, 1.0, 0.95), vec3(1.0, 0.55, 1.0), step(0.95, t));
	}
	return c;
}

const float SPIKE_WIDTH = 0.0006;

// One star per cell at most, kept inside a margin so it never needs the neighbouring cells.
vec3 star_layer(vec2 fuv, uint face, float cells, float prob, float energy, float px, uint seed, bool spikes) {
	const float MARGIN = 0.3;
	vec2 g = fuv * cells;
	vec2 cell = floor(g);
	vec3 h = hash3(uvec3(uvec2(cell + 8192.0), face + seed * 8u));
	if (h.z > prob * star_density) {
		return vec3(0.0);
	}
	vec3 h2 = hash3(uvec3(uvec2(cell + 8192.0), face + seed * 8u + 64u));
	float cell_ang = (PI * 0.5) / cells;
	vec2 dv = (g - cell - (MARGIN + (1.0 - 2.0 * MARGIN) * h.xy)) * cell_ang;
	float reach = MARGIN * cell_ang;
	// Fixed angular size; widened (with brightness divided by the extra area) only where pixels are coarser, so
	// stars look the same under XR variable-rate shading, whose coarse periphery has larger derivatives.
	float sigma_ref = min(star_size, reach * 0.3);
	float wide = max(px * 0.6, sigma_ref);
	float sigma = min(wide, reach * 0.3);
	float r2 = dot(dv, dv);
	float b = energy * (0.15 + pow(h2.x, 5.0) * 2.2);
	float twinkle = 1.0 - twinkle_amount + twinkle_amount * sin(TIME * twinkle_speed * (1.3 + 3.5 * h2.y) + h2.z * 60.0);
	float s = exp(-r2 / (2.0 * sigma * sigma)) * (sigma_ref * sigma_ref) / (wide * wide);
	if (spikes) {
		float bright = smoothstep(0.55, 0.95, h2.x);
		float fade = smoothstep(reach, reach * 0.35, max(abs(dv.x), abs(dv.y)));
		float w = max(px * 0.55, SPIKE_WIDTH);
		float sp = (exp(-abs(dv.y) / w) * exp(-abs(dv.x) / (reach * 0.22)) + exp(-abs(dv.x) / w) * exp(-abs(dv.y) / (reach * 0.22))) * (SPIKE_WIDTH / w);
		s += (sp * 0.35 + exp(-sqrt(r2) / (reach * 0.12)) * 0.12) * bright * fade;
	}
	return star_tint(fract(h2.y * 7.31 + h.x)) * b * twinkle * s;
}

float disc_mask(vec3 d, vec3 c, float r) {
	float a = acos(clamp(dot(d, c), -1.0, 1.0));
	return smoothstep(r + 0.002, r - 0.002, a);
}

vec3 ether_star(vec3 d, float px) {
	float c = dot(d, sun_dir);
	if (c < 0.0) {
		return vec3(0.0);
	}
	vec3 t = normalize(cross(sun_dir, vec3(0.3, 0.1, 1.0)));
	vec3 b = cross(sun_dir, t);
	vec2 p = vec2(dot(d, t), dot(d, b));
	float r = length(p);
	float pulse = 0.9 + 0.1 * sin(TIME * 0.7);
	float core = max(px, 0.0012);
	vec3 col = vec3(1.0, 0.98, 1.0) * exp(-r * r / (2.0 * core * core)) * 3.0 * pow(0.0012 / core, 2.0);
	col += vec3(0.62, 0.7, 1.0) * exp(-r / 0.006) * 0.9 * pulse;
	col += vec3(0.42, 0.25, 0.85) * exp(-r / 0.045) * 0.22 * pulse;
	col += vec3(0.15, 0.32, 0.55) * exp(-r / 0.2) * 0.06;
	float w = max(px * 0.7, 0.0008);
	float spike = exp(-abs(p.y) / w) * exp(-abs(p.x) / 0.07) + exp(-abs(p.x) / w) * exp(-abs(p.y) / 0.07);
	vec2 p45 = vec2(p.x + p.y, p.x - p.y) * 0.7071;
	spike += 0.4 * (exp(-abs(p45.y) / w) * exp(-abs(p45.x) / 0.035) + exp(-abs(p45.x) / w) * exp(-abs(p45.y) / 0.035));
	col += vec3(0.75, 0.82, 1.0) * spike * 0.8 * pulse * (0.0008 / w);
	return col;
}

vec3 meteor(vec3 d, float px) {
	const float DURATION = 0.9;
	float PERIOD = max(meteor_interval, DURATION + 0.1);
	float slot = floor(TIME / PERIOD);
	vec3 h = hash3(uvec3(uint(slot + 1000.0), 77u, 913u));
	float start = h.x * (PERIOD - DURATION);
	float prog = (TIME - slot * PERIOD - start) / DURATION;
	if (prog < 0.0 || prog > 1.0) {
		return vec3(0.0);
	}
	vec3 h2 = hash3(uvec3(uint(slot + 1000.0), 31u, 457u));
	float az = h.y * TAU;
	float el = mix(0.12, 1.1, h.z);
	vec3 a = vec3(cos(el) * sin(az), sin(el), -cos(el) * cos(az));
	vec3 tang = normalize(cross(a, normalize(h2 - 0.5 + vec3(0.0, 0.001, 0.0))));
	vec3 n = cross(a, tang);
	float travel = 0.45;
	float tail = 0.14;
	float head = prog * travel;
	float ang = atan(dot(d, tang), dot(d, a));
	float along = head - ang;
	if (along < 0.0 || along > tail) {
		return vec3(0.0);
	}
	float w = max(px * 0.8, 0.001);
	float line = exp(-abs(dot(d, n)) / w) * (0.001 / w);
	float fade = sin(prog * PI);
	float k = 1.0 - along / tail;
	return mix(vec3(0.5, 0.75, 1.0), vec3(1.0, 0.95, 1.0), k) * line * k * k * fade * 2.2 * meteor_energy;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = sample_panorama(d);
	if (!AT_CUBEMAP_PASS) {
		// Fixed pixel footprint, not dFdx/dFdy: Quest's variable-rate shading changes the derivatives across the
		// view, which made the stars brighter or dimmer in a head-locked rectangle.
		const float px = 0.0009;
		uint face;
		vec2 fuv = cube_coords(d, face);
		float band = exp(-pow(dot(d, band_normal) / 0.32, 2.0));
		float lum = dot(col, vec3(0.3, 0.5, 0.2));
		float dense = 0.18 + 0.55 * band + clamp(lum * 4.0, 0.0, 0.3);
		vec3 stars = star_layer(fuv, face, 220.0, dense, 0.22, px, 1u, false);
		stars += star_layer(fuv, face, 70.0, 0.32 + 0.3 * band, 0.55, px, 2u, false);
		stars += star_layer(fuv, face, 22.0, 0.3, 1.1, px, 3u, true);
		float occl = 1.0 - max(disc_mask(d, planet_dir, planet_radius), disc_mask(d, moon_dir, moon_radius));
		col += (stars * star_energy + ether_star(d, px) * sun_star_energy) * occl;
		if (meteors) {
			col += meteor(d, px) * occl;
		}
	}
	if (output_srgb) {
		col = max(col, vec3(0.0));
		col = mix(col * 12.92, 1.055 * pow(col, vec3(1.0 / 2.4)) - 0.055, step(vec3(0.0031308), col));
	}
	COLOR = col;
}
"""

# ============================================================================================================
# SKY SETTINGS: tweak these and restart the game. Defaults reproduce the current look.
# Colours are linear (not sRGB): Color(r, g, b) with values usually well below 1.0. Brightness/amount values are
# multipliers where 1.0 is the default look, 0.0 turns that element off.
# ============================================================================================================

# --- Layout (directions are "where in the sky"; y is up, they don't need to be normalised) ---
const SUN_DIRECTION := Vector3(2500, 6000, 1500) # the bright ether star; also aims the scene's light
const BAND_NORMAL := Vector3(0.35, 0.55, -0.75) # the nebula band runs around the sky perpendicular to this
const PLANET_DIRECTION := Vector3(-0.55, 0.3, -0.78)
const PLANET_RADIUS := 0.13 # radians (0.13 ≈ 7.5°)
const PLANET_AXIS := Vector3(0.45, 0.71, 0.55) # tilt of the planet's bands and rings
const MOON_DIRECTION := Vector3(-0.05, 0.42, -0.9)
const MOON_RADIUS := 0.028 # radians
const GALAXY_DIRECTION := Vector3(0.6, 0.75, -0.3)

# --- Show / hide ---
const SHOW_PLANET := true
const SHOW_MOON := true
const SHOW_GALAXY := true
const SHOOTING_STARS := true

# --- Nebula (baked once at startup) ---
const NEBULA_BRIGHTNESS := 0.8 # overall brightness of the baked backdrop (nebula, planet, moon, galaxy)
const NEBULA_AMOUNT := 1.0 # how much glowing gas there is
const NEBULA_SCALE := 3.2 # higher = smaller, busier clouds
const NEBULA_WARP := 3.2 # higher = more swirly, twisted clouds
const NEBULA_BAND_WIDTH := 0.24 # thickness of the main band across the sky
const NEBULA_DUST := 0.88 # darkness of the dust lanes inside the band (0 = none, 1 = black)
const NEBULA_VIOLET := Color(0.085, 0.022, 0.20)
const NEBULA_MAGENTA := Color(0.21, 0.018, 0.12)
const NEBULA_TEAL := Color(0.0, 0.12, 0.15)
const NEBULA_GOLD := Color(0.34, 0.18, 0.06) # the glowing core of the band

# --- Planet / galaxy (baked once at startup) ---
const PLANET_COLOR_A := Color(0.035, 0.085, 0.14) # the planet's two alternating band colours
const PLANET_COLOR_B := Color(0.17, 0.09, 0.30)
const PLANET_ATMOSPHERE := Color(0.06, 0.32, 0.42) # glow around the planet's sunlit edge
const GALAXY_SIZE := 0.1
const GALAXY_BRIGHTNESS := 1.0

# --- Stars (live, every frame) ---
const STAR_BRIGHTNESS := 1.0
const STAR_DENSITY := 1.0 # more or fewer stars (about 0.3–2.0)
const STAR_SIZE := 0.0008 # radians; about one pixel on Quest 3 / 1080p
const STAR_TWINKLE := 0.28 # 0 = steady, 0.5 = strong twinkle
const STAR_TWINKLE_SPEED := 1.0
const SUN_STAR_BRIGHTNESS := 1.0 # the big bright ether star and its light rays
const SHOOTING_STAR_INTERVAL := 11.0 # seconds between shooting stars (on average one per interval)
const SHOOTING_STAR_BRIGHTNESS := 1.0
const PANORAMA_WIDTH := 4096 # baked backdrop resolution on desktop (height is half)
const PANORAMA_WIDTH_LOW_END := 2048 # ...on Quest/Android and web
# ============================================================================================================

var sky: Sky
var sky_material: ShaderMaterial
var _bake_viewport: SubViewport


func _init() -> void:
	name = "SpaceSky"
	var low_end := OS.has_feature("mobile") or OS.has_feature("web")
	var width := PANORAMA_WIDTH_LOW_END if low_end else PANORAMA_WIDTH
	var params := {
		"sun_dir": SUN_DIRECTION.normalized(),
		"band_normal": BAND_NORMAL.normalized(),
		"planet_dir": PLANET_DIRECTION.normalized(),
		"planet_radius": PLANET_RADIUS,
		"moon_dir": MOON_DIRECTION.normalized(),
		"moon_radius": MOON_RADIUS,
	}

	_bake_viewport = SubViewport.new()
	_bake_viewport.name = "SkyBake"
	_bake_viewport.size = Vector2i(width, width / 2)
	_bake_viewport.disable_3d = true
	_bake_viewport.transparent_bg = false
	_bake_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	var bake_shader := Shader.new()
	bake_shader.code = BAKE_SHADER
	var bake_mat := ShaderMaterial.new()
	bake_mat.shader = bake_shader
	for key in params:
		bake_mat.set_shader_parameter(key, params[key])
	bake_mat.set_shader_parameter("planet_axis", PLANET_AXIS.normalized())
	bake_mat.set_shader_parameter("galaxy_dir", GALAXY_DIRECTION.normalized())
	bake_mat.set_shader_parameter("tex_size", Vector2(_bake_viewport.size))
	var bake_settings := {
		"nebula_amount": NEBULA_AMOUNT,
		"nebula_scale": NEBULA_SCALE,
		"nebula_warp": NEBULA_WARP,
		"band_width": NEBULA_BAND_WIDTH,
		"dust_lanes": NEBULA_DUST,
		"nebula_violet": _rgb(NEBULA_VIOLET),
		"nebula_magenta": _rgb(NEBULA_MAGENTA),
		"nebula_teal": _rgb(NEBULA_TEAL),
		"nebula_gold": _rgb(NEBULA_GOLD),
		"show_planet": SHOW_PLANET,
		"planet_color_a": _rgb(PLANET_COLOR_A),
		"planet_color_b": _rgb(PLANET_COLOR_B),
		"planet_atmosphere": _rgb(PLANET_ATMOSPHERE),
		"show_moon": SHOW_MOON,
		"show_galaxy": SHOW_GALAXY,
		"galaxy_size": GALAXY_SIZE,
		"galaxy_brightness": GALAXY_BRIGHTNESS,
	}
	for key in bake_settings:
		bake_mat.set_shader_parameter(key, bake_settings[key])
	var rect := ColorRect.new()
	rect.material = bake_mat
	rect.size = Vector2(_bake_viewport.size)
	_bake_viewport.add_child(rect)
	add_child(_bake_viewport)

	var sky_shader := Shader.new()
	sky_shader.code = SKY_SHADER
	sky_material = ShaderMaterial.new()
	sky_material.shader = sky_shader
	for key in params:
		sky_material.set_shader_parameter(key, params[key])
	sky_material.set_shader_parameter("panorama", _bake_viewport.get_texture())
	sky_material.set_shader_parameter("output_srgb", RenderingServer.get_current_rendering_method() == "gl_compatibility")
	var sky_settings := {
		"nebula_energy": NEBULA_BRIGHTNESS,
		"star_energy": STAR_BRIGHTNESS,
		"star_density": STAR_DENSITY,
		"star_size": STAR_SIZE,
		"twinkle_amount": STAR_TWINKLE,
		"twinkle_speed": STAR_TWINKLE_SPEED,
		"sun_star_energy": SUN_STAR_BRIGHTNESS,
		"meteors": SHOOTING_STARS,
		"meteor_interval": SHOOTING_STAR_INTERVAL,
		"meteor_energy": SHOOTING_STAR_BRIGHTNESS,
	}
	for key in sky_settings:
		sky_material.set_shader_parameter(key, sky_settings[key])
	# Hidden bodies must not block the stars behind them (a negative radius never covers anything).
	if not SHOW_PLANET:
		sky_material.set_shader_parameter("planet_radius", -1.0)
	if not SHOW_MOON:
		sky_material.set_shader_parameter("moon_radius", -1.0)

	sky = Sky.new()
	sky.sky_material = sky_material
	# Ambient/reflections don't sample the sky; a tiny radiance map only feeds aerial-perspective fog.
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL


func apply_to(env: Environment) -> void:
	env.background_mode = Environment.BG_SKY
	env.sky = sky


static func _rgb(c: Color) -> Vector3:
	return Vector3(c.r, c.g, c.b)
