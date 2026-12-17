/*
  Iris にブール設定として認識させるための参照
  (Iris は #ifdef / #ifndef で一度も参照されない define をブール設定として扱わないため)
*/
#ifndef SETTINGS_BOOL_REFS_GLSL
#define SETTINGS_BOOL_REFS_GLSL

//@include "/lib/settings/light.glsl"
//@include "/lib/settings/surface.glsl"
//@include "/lib/settings/sky.glsl"
//@include "/lib/settings/post.glsl"

#ifdef VOXEL_LOD
#endif
#ifdef FLOODFILL
#endif
#ifdef TRANSLUCENT_BLOCK_CAUSTIC_CLEAR
#endif
#ifdef GLASS_CAUSTIC_STAINED
#endif
#ifdef GLASS_CAUSTIC_PANES
#endif
#ifdef LIGHT_VANILLA_BLOCKLIGHT
#endif
#ifdef LIGHT_FLICKER
#endif
#ifdef DECOR_LAPIS
#endif
#ifdef DECOR_EMERALD
#endif
#ifdef DECOR_DIAMOND
#endif
#ifdef DECOR_GOLD
#endif
#ifdef DECOR_REDSTONE
#endif
#ifdef DECOR_AMETHYST
#endif
#ifdef GLOW_LICHEN_LIGHT
#endif
#ifdef LIGHT_SHADOWS
#endif
#ifdef LIGHT_TRACE_SPLIT
#endif
#ifdef LIGHT_SHAPE_TRACE
#endif
#ifdef LIGHT_TORCH_FLAME
#endif
#ifdef LIGHT_TRANSLUCENT_TINT
#endif
#ifdef LIGHT_SPECULAR
#endif
#ifdef LIGHT_SPECULAR_OCCLUSION
#endif
#ifdef LIGHT_ENTITY_OCCLUSION
#endif
#ifdef LIGHT_PLAYER_OCCLUSION
#endif
#ifdef LIGHT_CONTACT_SHADOWS
#endif
#ifdef HAND_LIGHT
#endif
#ifdef HAND_LIGHT_RAYS
#endif
#ifdef HAND_LIGHT_SS_SHADOWS
#endif
#ifdef ENTITY_LIGHTS
#endif
#ifdef ITEM_LIGHTS
#endif
#ifdef PROJECTILE_LIGHTS
#endif
#ifdef BURNING_ENTITY_LIGHTS
#endif
#ifdef GLOWING_ENTITY_LIGHTS
#endif
#ifdef CHARGED_CREEPER_LIGHT
#endif
#ifdef FIREWORK_LIGHT
#endif
#ifdef FIREWORK_FAR_SHADOWS
#endif
#ifdef GENERIC_LIGHT
#endif
#ifdef GENERIC_LIGHT_TEST
#endif
#ifdef SHADOW_LOD
#endif
#ifdef SHADOW_PROP_LOD
#endif
#ifdef SHADOW_BACK_FACE_LOD
#endif
#ifdef SHADOW_COLORED
#endif
#ifdef GLASS_REAL_HIGHLIGHTS
#endif
#ifdef TRANSLUCENT_BLOCK_REFRACTION_TRACE
#endif
#ifdef ENTITY_SHADOWS
#endif
#ifdef BLOCK_ENTITY_SHADOWS
#endif
#ifdef SCREEN_SPACE_SHADOWS
#endif
#ifdef WATER_OFFSCREEN_GI
#endif
#ifdef GI_ENTITY_OCCLUSION
#endif
#ifdef GI_BOUNCE_TEXTURE
#endif
#ifdef GI_VANILLA_SKYLIGHT
#endif
#ifdef GI_SKY_COARSE
#endif
#ifdef GI_SKY_HEIGHTFIELD
#endif
#ifdef GI_HIT_REUSE
#endif
#ifdef REFLECTOR_LIGHT
#endif
#ifdef REFLECTOR_SUN
#endif
#ifdef REFLECTOR_BLOCKLIGHT
#endif
#ifdef REFLECTOR_GEM_PATTERN
#endif
#ifdef REFLECTOR_METAL_PATTERN
#endif
#ifdef WATER_REFLECT_LIGHT
#endif
#ifdef REFLECTOR_BOUNCE
#endif
#ifdef REFLECTOR_REREFLECT
#endif
#ifdef REFLECTOR_FOG
#endif
#ifdef REFLECTOR_WATER_FOG
#endif
#ifdef REFLECTOR_ENTITY_SHADOWS
#endif
#ifdef REFLECTOR_GLINT
#endif
#ifdef NORMAL_MAPPING
#endif
#ifdef GENERATED_NORMALS
#endif
#ifdef GENERATED_NORMAL_ENTITIES
#endif
#ifdef AUTO_METAL_PARTS
#endif
#ifdef POM
#endif
#ifdef POM_SHADOW
#endif
#ifdef SSS
#endif
#ifdef ENTITY_SSS
#endif
#ifdef WAVING_PLANTS
#endif
#ifdef WAVING_LEAVES
#endif
#ifdef RAIN_PUDDLES
#endif
#ifdef PUDDLE_CAUSTICS
#endif
#ifdef RAIN_WET_WIND
#endif
#ifdef PUDDLE_SHARD_RIPPLES
#endif
#ifdef EMISSION_GLARE
#endif
#ifdef EMISSION_BEACON_SCATTER
#endif
#ifdef FIREWORK_GLOW
#endif
#ifdef WATER_WAVES
#endif
#ifdef WATER_GLITTER
#endif
#ifdef WATER_NEAR_GLINT
#endif
#ifdef WATER_PARALLAX
#endif
#ifdef WATER_REFRACTION_ENTITIES
#endif
#ifdef WATER_CAUSTICS
#endif
#ifdef WATER_CHROMATIC_ABERRATION
#endif
#ifdef WATER_LIGHT_REFRACTION_LAMPS
#endif
#ifdef WATER_LAMP_CAUSTICS
#endif
#ifdef WATER_LAMP_IN_CAUSTICS
#endif
#ifdef WATER_TEXTURE
#endif
#ifdef WATER_SHAFTS
#endif
#ifdef EMISSIVE_REFLECTION_IMAGE_ONLY
#endif
#ifdef SPECULAR_SPARKLE
#endif
#ifdef STARS
#endif
#ifdef STAR_CATALOG
#endif
#ifdef STAR_FAINT
#endif
#ifdef STAR_TURBULENCE
#endif
#ifdef STAR_OVERLAY_LINES
#endif
#ifdef STAR_OVERLAY_MARKS
#endif
#ifdef STAR_OVERLAY_GRID
#endif
#ifdef STAR_OVERLAY_DEEP_SKY
#endif
#ifdef CLOUD_TEMPORAL
#endif
#ifdef CLOUD_CHECKERBOARD
#endif
#ifdef CLOUD_LIGHT_EARLY_EXIT
#endif
#ifdef CLOUD_CIRRUS
#endif
#ifdef CLOUD_CUMULONIMBUS
#endif
#ifdef CLOUD_SHADOWS
#endif
#ifdef CLOUD_FIREWORK_LIGHT
#endif
#ifdef FOG_BIOME
#endif
#ifdef FOG_LAYER
#endif
#ifdef FOG_MOUNTAIN
#endif
#ifdef FOG_WEATHER
#endif
#ifdef FOG_MIST
#endif
#ifdef FOG_SEA
#endif
#ifdef VL
#endif
#ifdef VL_COLORED_SHADOWS
#endif
#ifdef FOG_BLOCKLIGHT
#endif
#ifdef FOG_CLOUD_SHADOWS
#endif
#ifdef VL_FAR
#endif
#ifdef CAVE_LEAK_PREVENTION
#endif
#ifdef GODRAYS
#endif
#ifdef BORDER_FOG
#endif
#ifdef RAIN_ZENITH_DROPS
#endif
#ifdef RAIN_FAR_LAMPS
#endif
#ifdef RAIN_WIND_OCCLUSION
#endif
#ifdef RAIN_BANDS
#endif
#ifdef RAIN_SPLASH
#endif
#ifdef TAA
#endif
#ifdef DOF
#endif
#ifdef DOF_BACKGROUND_TRACE
#endif
#ifdef DOF_FOCUS_GLASS
#endif
#ifdef DOF_FOCUS_WATER
#endif
#ifdef MOTION_BLUR
#endif
#ifdef SHUTTER
#endif
#ifdef LENS_FLARE
#endif
#ifdef LENS_GHOSTS
#endif
#ifdef LENS_SCREEN_FLARE
#endif
#ifdef LENS_SCREEN_GHOSTS
#endif
#ifdef LENS_STARBURST
#endif
#ifdef LENS_HALO
#endif
#ifdef LENS_DIRT
#endif
#ifdef LENS_VEILING_GLARE
#endif
#ifdef LENS_DISTORTION
#endif
#ifdef LENS_CHROMATIC
#endif
#ifdef LENS_AXIAL_CA
#endif
#ifdef LENS_SOFT_FOCUS
#endif
#ifdef LENS_SWIRL
#endif
#ifdef LENS_OPTICAL_VIGNETTING
#endif
#ifdef LENS_HALATION
#endif
#ifdef BLOOM
#endif
#ifdef EXPOSURE_PHYSICAL_LIGHT
#endif
#ifdef EXPOSURE_ISO_AUTO
#endif
#ifdef EXPOSURE_ISO_AUTO_M
#endif
#ifdef CAMERA_PL
#endif
#ifdef EXPOSURE_DR
#endif
#ifdef GRADING
#endif
#ifdef SELECTION_OUTLINE
#endif
#ifdef ANALOG
#endif
#ifdef ANALOG_SMEAR
#endif
#ifdef ANALOG_BLOOMING
#endif
#ifdef ANALOG_RESOLUTION
#endif
#ifdef ANALOG_KNEE
#endif
#ifdef ANALOG_SHARPEN
#endif
#ifdef ANALOG_NOISE
#endif
#ifdef ANALOG_SHOT_NOISE
#endif
#ifdef ANALOG_DARK_NOISE
#endif
#ifdef ANALOG_CHROMA_NOISE
#endif
#ifdef ANALOG_FPN
#endif
#ifdef ANALOG_HOT_PIXELS
#endif
#ifdef ANALOG_INTERLACE
#endif
#ifdef ANALOG_BLOCK
#endif
#ifdef ANALOG_MOSQUITO
#endif
#ifdef ANALOG_DROPOUT
#endif
#ifdef ANALOG_CHROMA
#endif

#endif // SETTINGS_BOOL_REFS_GLSL
