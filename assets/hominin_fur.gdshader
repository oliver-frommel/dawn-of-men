shader_type spatial;

uniform vec3 fur_tone : source_color = vec3(0.42, 0.29, 0.20);
uniform float model_opacity : hint_range(0.0, 1.0) = 1.0;
varying vec3 local_position;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.yxz + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 cell = floor(p);
	vec3 blend = fract(p);
	blend = blend * blend * (3.0 - 2.0 * blend);
	float c000 = hash31(cell + vec3(0.0, 0.0, 0.0));
	float c100 = hash31(cell + vec3(1.0, 0.0, 0.0));
	float c010 = hash31(cell + vec3(0.0, 1.0, 0.0));
	float c110 = hash31(cell + vec3(1.0, 1.0, 0.0));
	float c001 = hash31(cell + vec3(0.0, 0.0, 1.0));
	float c101 = hash31(cell + vec3(1.0, 0.0, 1.0));
	float c011 = hash31(cell + vec3(0.0, 1.0, 1.0));
	float c111 = hash31(cell + vec3(1.0, 1.0, 1.0));
	float z0 = mix(mix(c000, c100, blend.x), mix(c010, c110, blend.x), blend.y);
	float z1 = mix(mix(c001, c101, blend.x), mix(c011, c111, blend.x), blend.y);
	return mix(z0, z1, blend.z);
}

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	// Mask the same screen pixels on every body part during the fade.
	if (model_opacity < 1.0 && hash31(vec3(floor(FRAGCOORD.xy), 0.0)) >= model_opacity) {
		discard;
	}
	// Anisotropic noise stretched vertically along coat grain so fur flows naturally without swimming.
	float tufts = value_noise(vec3(local_position.x * 26.0, local_position.y * 10.0, local_position.z * 26.0));
	float strands = value_noise(vec3(local_position.x * 78.0, local_position.y * 22.0, local_position.z * 78.0));
	float rim = pow(1.0 - max(dot(normalize(NORMAL), normalize(VIEW)), 0.0), 2.6);
	vec3 coat = fur_tone * COLOR.rgb * (0.72 + tufts * 0.22 + strands * 0.14);
	ALBEDO = coat + fur_tone * 0.22 * rim;
	ROUGHNESS = 0.98;
	SPECULAR = 0.06;
}
