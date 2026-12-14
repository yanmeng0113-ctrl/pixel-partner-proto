shader_type canvas_item;
render_mode unshaded;

// Animated views set the pose uniforms. Static portraits use zero defaults.
// Nearest sampled data texture: RG holds a source texel; B=1 identity, B=2 empty.
uniform sampler2D strike_uv : filter_nearest, repeat_disable;
uniform int strike_frame = 0;
uniform vec4 tail_tip = vec4(0.0);
uniform int lids = 0;
uniform vec4 gesture_zone = vec4(0.0);
uniform vec2 gesture_shift = vec2(0.0);
uniform vec4 eyes;
uniform float ground;
uniform bool seated_cat;
uniform vec4 iris;
uniform int tone;
uniform int blaze;
uniform bool bib;
uniform bool socks;
uniform sampler2D coat_map : filter_linear, repeat_disable;
uniform bool mapped_body = false;
uniform bool mapped_face = false;

// Keep ink, expression, lighting and alpha from the approved stage sprite.
vec3 paint(vec3 base, vec4 swatch, float luma, float amount) {
	float shade = 0.74 + 0.39 * luma;
	return mix(base, swatch.rgb * shade, swatch.a * amount * smoothstep(0.12, 0.205, luma));
}

void fragment() {
	// Use texture coordinates so the same markings follow facing, bounce and scale.
	vec2 pos = UV * 256.0;
	bool moved = false;
	if (strike_frame > 0) {
		vec2 cell = clamp(floor(pos), vec2(0.0), vec2(255.0));
		vec2 atlas = (cell + vec2(float(strike_frame-1)*256.0, 0.0) + 0.5) / vec2(1280.0, 256.0);
		vec3 lookup = floor(texture(strike_uv, atlas).rgb * 255.0 + vec3(0.5));
		if (lookup.b > 1.5) {
			discard;
		}
		if (lookup.b < 0.5) {
			pos = lookup.rg + 0.5;
			moved = true;
		}
	}
	// A single continuous displacement, never a detached or erased layer.
	// The 20 px falloffs are wider than the maximum 4 px tip travel.
	if (strike_frame == 0 && tail_tip.w != 0.0 && pos.x > tail_tip.x && pos.y > tail_tip.y && pos.y < tail_tip.z) {
		float tip = smoothstep(tail_tip.x, tail_tip.x + 20.0, pos.x)
			* smoothstep(tail_tip.y, tail_tip.y + 20.0, pos.y)
			* (1.0 - smoothstep(tail_tip.z - 30.0, tail_tip.z, pos.y));
		pos -= vec2(0.8, -0.6) * (tip * tail_tip.w);
		moved = true;
	}
	if (strike_frame == 0 && gesture_shift != vec2(0.0)) {
		vec2 offset = (pos - gesture_zone.xy) / max(gesture_zone.zw, vec2(1.0));
		float region = 1.0 - smoothstep(0.08, 1.0, length(offset));
		pos -= gesture_shift * region;
		moved = moved || region > 0.0;
	}
	if (moved) {
		COLOR = texture(TEXTURE, pos / 256.0);
	}
	vec2 pixel = floor(pos) + 0.5;
	vec2 axis = eyes.zw - eyes.xy;
	float span = max(length(axis), 1.0);
	axis /= span;
	vec2 offset = (pixel - 0.5 * (eyes.xy + eyes.zw)) / span;
	vec2 p = vec2(dot(offset, axis), dot(offset, vec2(-axis.y, axis.x)));
	float radius = length((vec2(abs(p.x), p.y) - vec2(0.5, 0.0)) / vec2(0.213, 0.27));
	vec3 c = COLOR.rgb;
	float light = dot(c, vec3(0.30, 0.59, 0.11));
	if (mapped_body && radius > 1.18) {
		float top = (eyes.y + eyes.w) * 0.5 + span * 0.24;
		vec2 body = vec2((pixel.x - 22.0) / 212.0, (pixel.y - top) / max(ground - top, 1.0));
		if (all(greaterThanEqual(body, vec2(0.0))) && all(lessThan(body, vec2(1.0)))) {
			vec2 cell = clamp((floor(body * vec2(64.0, 48.0)) + 0.5) / 4.0, vec2(0.5), vec2(15.5, 11.5));
			vec4 swatch = texture(coat_map, cell / vec2(16.0, 21.0));
			swatch.rgb /= max(swatch.a, 0.01);
			float back = max(smoothstep(0.55, 0.82, p.y), smoothstep(1.05, 1.33, abs(p.x)));
			c = paint(c, swatch, light, 0.49 * back);
		}
	}
	if (mapped_face && radius > 1.08 && length(p + vec2(0.0, 0.12)) < 0.92) {
		vec2 face = (p + vec2(1.0, 0.90)) / vec2(2.0, 1.5);
		if (all(greaterThanEqual(face, vec2(0.0))) && all(lessThan(face, vec2(1.0)))) {
			vec2 cell = clamp((floor(face * vec2(36.0, 27.0)) + 0.5) / 3.0, vec2(0.5), vec2(11.5, 8.5));
			vec4 swatch = texture(coat_map, (cell + vec2(0.0, 12.0)) / vec2(16.0, 21.0));
			swatch.rgb /= max(swatch.a, 0.01);
			float cheek = 1.0 - smoothstep(0.73, 0.92, length(p + vec2(0.0, 0.12)));
			c = paint(c, swatch, light, 0.64 * cheek);
		}
	}
	float fur = smoothstep(0.115, 0.225, light) * (1.0 - smoothstep(0.80, 0.99, light));
	vec3 tint = c;
	if (tone == 1) {
		tint = mix(c, vec3(1.0, 0.965, 0.92), 0.24);
	} else if (tone == 2) {
		tint *= vec3(0.78, 0.73, 0.73);
	} else if (tone == 3) {
		tint = c * vec3(1.10, 0.95, 0.80) + vec3(0.055, 0.012, 0.0);
	} else if (tone == 4) {
		tint = c * vec3(0.83, 0.97, 1.13) + vec3(0.0, 0.02, 0.07);
	}
	if (radius > 1.05) {
		c = mix(c, tint, fur);
	}
	// The lower curve of the iris carries the colour. Preserve the pupil, glint and ink.
	if (iris.a > 0.0 && radius < 1.0 && light < 0.77 && p.y > -0.09) {
		float ring = smoothstep(0.22, 0.67, radius) * (1.0 - smoothstep(0.84, 1.0, radius));
		float weight = max(ring * smoothstep(-0.08, 0.10, p.y), smoothstep(0.19, 0.34, light));
		c = mix(c, iris.rgb * clamp(light * 1.9 + 0.29, 0.43, 1.12), weight * 0.95);
	}
	bool stripe = blaze != 0 && p.y > -0.72 && p.y < 0.15 && abs(p.x) < 0.076 + 0.11 * abs(p.y + 0.18);
	bool chest = bib && p.y > 0.76 && p.y < 1.47 && abs(p.x - 0.16) < 0.32 - 0.44 * (p.y - 0.76);
	bool paws = socks && pixel.y > ground - 21.0 + 3.0 * sin(pixel.x * 0.14);
	if (socks && seated_cat) {
		// Keep the curled tail and pink pads on the raised paw in their original colours.
		bool raised = length(p - vec2(-0.56, 1.00)) < 0.32 && c.g > c.b;
		paws = (paws && pixel.x < eyes.z + span * 0.65) || raised;
	}
	if (chest || stripe || paws) {
		vec3 mark = stripe && blaze == 2 ? vec3(0.17, 0.115, 0.13) : vec3(1.0, 0.965, 0.915);
		c = mix(c, mark, smoothstep(0.12, 0.22, light) * 0.82);
	}
	// Stepped eyelids: sample the fur above each eye, then ink a smile or sleep arc.
	if (strike_frame == 0 && lids != 0) {
		vec2 eye = p.x < 0.0 ? eyes.xy : eyes.zw;
		vec2 extent = vec2(clamp(span * (p.x < 0.0 ? 0.28 : 0.34), 10.0, 18.0), clamp(span * 0.36, 13.0, 18.0));
		vec2 d = (pixel - eye) / extent;
		if (dot(d, d) < 1.08) {
			vec4 fur = texture(TEXTURE, (eye + vec2(d.x * extent.x * 0.56, -extent.y - 3.0)) / 256.0);
			if (fur.a < 0.6) {
				fur = texture(TEXTURE, (eye + vec2(-sign(p.x) * extent.x, 0.0)) / 256.0);
			}
			float arc = (lids == 2 ? -1.0 : 1.0) * (0.25 - 0.43 * d.x * d.x);
			c = mix(fur.rgb, vec3(0.98, 0.76, 0.63), 0.10);
			if (abs(d.x) < 0.80 && abs(d.y - arc) < 0.15) {
				c = vec3(0.14, 0.075, 0.095);
			}
		}
	}
	COLOR.rgb = clamp(c, 0.0, 1.0);
}
