// Spike 6011 viewer: one shader, four ways to read the union's vertex data.
shader_type spatial;
render_mode cull_back;

uniform sampler2D tex : source_color, filter_nearest;
uniform int mode = 0;             // 0 texture by UV, 1 part by UV2, 2 vertex colour, 3 bone
uniform bool planted = false;     // UV moved to each column's middle row: the stripes must go
uniform vec4 part_colours[12] : source_color;
uniform int part_count = 16;

varying vec2 v_uv2;
varying vec4 v_colour;
varying float v_bone;

void vertex() {
	v_uv2 = UV2;
	v_colour = COLOR;
	v_bone = float(BONE_INDICES.x);
}

void fragment() {
	vec3 c;
	if (mode == 0) {
		vec2 uv = planted ? vec2(UV.x, 0.5) : UV;
		c = texture(tex, uv).rgb;
	} else if (mode == 1) {
		int i = int(round(v_uv2.x));
		c = part_colours[i % 12].rgb;
	} else if (mode == 2) {
		c = v_colour.rgb;
	} else {
		c = part_colours[int(round(v_bone)) * 2 % 12].rgb;
	}
	ALBEDO = c;
	ROUGHNESS = 1.0;
}
