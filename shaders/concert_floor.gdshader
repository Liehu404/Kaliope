shader_type spatial;
render_mode unshaded;
global uniform vec3 pal2;
global uniform vec3 pal3;
global uniform float g_beatp;
uniform float T;
varying vec2 pos;
void vertex(){pos=(MODEL_MATRIX*vec4(VERTEX,1.)).xz;}
void fragment(){
	float depth=1.0-smoothstep(-8.,3.,pos.y);
	vec3 col=mix(vec3(.009,.013,.028),vec3(.045,.053,.082),depth);
	float gr=abs(fract(pos.x*.52+.015*sin(pos.y*4.))-.5);
	float seams=(1.-smoothstep(.0,.013+fwidth(gr),gr));
	col+=pal3*.07*seams;
	float cone=exp(-abs(pos.x-1.4-pos.y*.25)*1.9)+exp(-abs(pos.x+3.3+pos.y*.18)*2.2);
	col+=mix(pal3,pal2,.48)*cone*.13*(.85+.15*sin(pos.y*8.));
	float mark=1.-smoothstep(.012,.035,abs(length((pos-vec2(.32,1.))*vec2(1.,1.11))-1.32));
	col+=vec3(.34,.21,.10)*mark;
	ALBEDO=col;
}
