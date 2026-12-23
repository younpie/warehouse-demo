shader_type spatial;
render_mode blend_add, depth_draw_never, cull_disabled, ambient_light_disabled, fog_disabled;

varying float visibility;

void vertex() {
	// Billboard about each particle's world position. Fade before crossing the lens.
	vec3 center = MODELVIEW_MATRIX[3].xyz;
	float d = length(center);
	float size = length(MODEL_MATRIX[0].xyz);
	visibility = smoothstep(0.40,1.10,d)*(1.0-smoothstep(5.5,9.5,d));
	center.xy += VERTEX.xy*size*clamp(d/2.3,0.54,1.75);
	POSITION = PROJECTION_MATRIX*vec4(center,1.0);
}

void fragment() {
	vec2 p = (UV-0.5)*2.0;
	float r = dot(p,p);
	ALBEDO = vec3(1.0,0.96,0.87);
	ALPHA = COLOR.a*visibility*(0.64*exp(-5.5*r)+0.24*max(0.0,1.0-r));
}

void light() {
	// Scatter only incident light, including spot cone falloff and shadowing.
	DIFFUSE_LIGHT += LIGHT_COLOR * ATTENUATION * 0.21;
}
