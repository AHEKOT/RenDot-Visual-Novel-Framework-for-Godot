#include "skin.gdshaderinc"
uniform vec4 dynamics;
uniform float dark;
uniform float shade;
varying vec4 side;

void vertex() {
	int i = (VERTEX_ID + first_vertex) * 8;
	vec4 a = read4(i), b = read4(i+1);
	vec4 m = read4(i+4), n = read4(i+5), p = read4(i+6);
	rest = a.xyz + dynamics.x * m.xyz + dynamics.y * vec3(m.w, n.xy)
		+ dynamics.z * vec3(n.zw, p.x) + dynamics.w * p.yzw;
	vec3 norm;
	vec3 x = skin(rest, vec3(a.w,b.xy), read4(i+2), read4(i+3), norm);
	N = norm;
	UV = vec2(b.z, 1.0-b.w);
	side = read4(i+7);
	side.y = 1.0-side.y;
	VERTEX = vec3(x.x + shade*.31, x.z-shade, -x.y-shade*2.0);
}
