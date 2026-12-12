// Spike 6011: the dress's material, held to the colour checker (chart.gd): toon shading as three-vrm's MToon
// does it, with the texture as the lit colour and the texture times the shade colour on the side away from the
// light. No ambient: what the light does not reach is the shade colour, as the chart measures it.
// mode 1 to 3 are the viewer's attribute views (part by UV2, vertex colour, bone), drawn with the same light.
shader_type spatial;
render_mode cull_disabled, specular_disabled, ambient_light_disabled; // double-sided cloth

uniform sampler2D tex : source_color, filter_nearest;
uniform sampler2D tex_linear : filter_nearest; // the planted lane: the same texture read as linear
uniform bool linear_lane = false;
uniform vec4 shade_color : source_color = vec4(0.784, 0.706, 0.824, 1.0); // #C8B4D2, as level 1
uniform sampler2D puzzle_tex : source_color, filter_linear_mipmap;
uniform int mode = 0; // 5: the PuzzlePole through UV2, unlit; 4: part ID, unlit (red = index * 8 in sRGB), for level 2's region masks
uniform bool planted = false; // UV moved to each column's middle row: the stripes must go
uniform vec4 part_colours[12] : source_color;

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
		c = linear_lane ? texture(tex_linear, uv).rgb : texture(tex, uv).rgb;
	} else if (mode == 1) {
		c = part_colours[int(round(v_uv2.x)) % 12].rgb;
	} else if (mode == 2) {
		c = v_colour.rgb;
	} else {
		c = part_colours[int(round(v_bone)) * 2 % 12].rgb;
	}
	ALBEDO = c;
	if (mode == 5) {
		ALBEDO = vec3(0.0);
		EMISSION = texture(puzzle_tex, v_uv2).rgb;
	}
	if (mode == 4) {
		float id = round(v_uv2.x) * 8.0 / 255.0;
		ALBEDO = vec3(0.0);
		EMISSION = vec3(id <= 0.04045 ? id / 12.92 : pow((id + 0.055) / 1.055, 2.4), 0.0, 0.0);
	}
}

void light() {
	// A hard toon step on the light's side; cloth is double-sided, so the face the camera sees decides.
	float lit = step(0.0, dot(NORMAL, LIGHT));
	DIFFUSE_LIGHT += mix(shade_color.rgb, vec3(1.0), lit) * LIGHT_COLOR * ATTENUATION;
}
