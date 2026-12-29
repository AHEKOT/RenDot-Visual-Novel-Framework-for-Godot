shader_type spatial;
render_mode unshaded, fog_disabled, shadows_disabled, cull_disabled;
#include "skin.gdshaderinc"
uniform float contour;
varying vec3 mask;

void vertex() {
	int i = VERTEX_ID * 6;
	vec4 a = read4(i), b = read4(i+1), c = read4(i+2);
	vec4 d = read4(i+3), e = read4(i+4);
	rest = a.xyz;
	UV = vec2(b.z, 1.0-b.w);
	UV2 = vec2(c.x, 1.0-c.y);
	mask = vec3(c.zw, d.x);
	vec3 norm;
	vec3 x = skin(rest, vec3(a.w, b.xy), vec4(d.yzw, e.x), vec4(e.yzw, read4(i+5).x), norm);
	N = norm;
	x += N * contour;
	VERTEX = vec3(x.x, x.z, -x.y);
}

void fragment() {
	if (FRONT_FACING == (contour > 0.0)) discard;
	float small = smoothstep(245.0, 292.0, abs(rest.x));
	vec3 edge = mix(vec3(.28,.128,.108), vec3(.39,.18,.12), small);
	vec3 n = normalize(N);
	float lit = dot(n, normalize(vec3(-.34,-.78,.52)));
	vec4 base = texture(art, UV);
	vec3 color = mix(vec3(.977,.77,.69), base.rgb, mask.r * base.a);
	vec3 hand = texture(detail, UV2).rgb;
	color = mix(color, hand, mask.g * smoothstep(.035,.13,hand.r-hand.b));
	vec3 tint = mix(vec3(.876,.765,.725), vec3(.967,.94,.922), smoothstep(.19,.25,lit));
	color *= mix(tint, vec3(1.0), smoothstep(.22,.78,lit)) * pow(max(.01,mask.b),.51);
	color = mix(color, edge, .36 * (1.0-smoothstep(.03,.24,-n.y)));
	ALBEDO = output_color(contour > 0.0 ? edge : color);
}
