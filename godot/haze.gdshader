// The air around a planet: a glow along its edge, on the sunlit side. Drawn on a
// sphere as big as the top of the atmosphere. No game rules here.
shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, fog_disabled;

uniform vec3 color : source_color = vec3(0.45, 0.65, 1.0);
uniform float surface = 0.9; // planet radius / atmosphere radius
uniform float strength = 1.0; // fades out on the way down, as the sky fades in
uniform vec3 sun_direction = vec3(0.0, 1.0, 0.0); // towards the sun, in the scene

varying vec3 centre; // in view space
varying float outer;

void vertex() {
	centre = (MODELVIEW_MATRIX * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	outer = length(MODEL_MATRIX[0].xyz);
}

void fragment() {
	// How close the line of sight passes to the planet's centre.
	// Only ahead of the camera: from inside the air, looking up, that is here.
	vec3 ray = normalize(VERTEX);
	vec3 nearest = ray * max(dot(ray, centre), 0.0) - centre;
	float depth = clamp((outer - length(nearest)) / (outer * (1.0 - surface)), 0.0, 1.0);
	vec3 sun = (VIEW_MATRIX * vec4(sun_direction, 0.0)).xyz;
	float daylight = clamp(dot(normalize(nearest), sun) * 4.0 + 0.5, 0.05, 1.0);
	ALBEDO = color;
	ALPHA = depth * depth * 0.8 * daylight * strength;
}
