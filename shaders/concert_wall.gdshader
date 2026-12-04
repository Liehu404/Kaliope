shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://shaders/noise.gdshaderinc"
global uniform vec3 pal0;
global uniform vec3 pal1;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform vec3 accent;
global uniform float g_beat;
uniform float T;
uniform float impact;
varying vec2 local;
void vertex(){ local=VERTEX.xy; }
void fragment(){
	vec2 p=local*0.084;
	float w=sin(p.x*2.8+T*0.19)*0.33+sin(p.x*1.75-T*0.12)*0.27;
	float drift=fbm4(p*2.3+vec2(T*0.023,0.0));
	float ribbon=p.y+w+0.43*drift;
	vec3 dark=mix(vec3(0.008,0.012,0.039),pal0,0.46);
	vec3 tint=mix(pal1,vec3(0.68,0.115,0.105),0.37);
	vec3 c=mix(dark,tint*0.44,smoothstep(-.48,.75,ribbon));
	float iso=abs(fract(ribbon*17.0)-.5);
	float line=1.0-smoothstep(.018,.022+fwidth(ribbon)*18.0,iso);
	c+=mix(pal3,vec3(.75,.44,.27),.48)*line*(.12+.20*smoothstep(-.1,.5,p.x));
	float cut=smoothstep(-.006,.006,ribbon-.29);
	c+=pal2*.065*cut;
	c+=accent*(.015*g_beat+.045*impact)*line;
	ALBEDO=c;
}
