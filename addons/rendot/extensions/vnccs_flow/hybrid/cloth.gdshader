shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled;
#include "cloth.gdshaderinc"
void fragment() {
	vec4 c = texture(art, UV);
	vec4 profile = texture(detail, side.xy);
	c.rgb = mix(c.rgb, profile.rgb, profile.a * side.z);
	if (c.a < .4 && side.w < .5) discard;
	if (c.a < .4) c.rgb = profile.rgb;
	vec3 n = normalize(N);
	float lit = dot(n, normalize(vec3(-.31,-.841,.445)));
	vec3 tone = mix(vec3(.823,.782,.739), vec3(.974,.964,.95), smoothstep(.145,.23,lit));
	tone = mix(tone, vec3(1.0), smoothstep(.22,.8,lit));
	float edge = .38 * (1.0-smoothstep(.014,.18,abs(n.y)));
	ALBEDO = output_color(mix(c.rgb*tone*(1.0-dark*.58), vec3(.128,.076,.06), edge));
}
