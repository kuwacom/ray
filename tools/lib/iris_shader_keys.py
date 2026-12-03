"""影響の表示用の ShaderKey と、Iris がファイル名を解決する fallback の対応"""

# Iris 26.1 の ShaderKey / ProgramId。mid で無い変種も保守的に候補に含める
KEYS = {
    "gbuffers_basic": "basic basic_color leash",
    "gbuffers_textured": "textured textured_color",
    "gbuffers_spidereyes": "sps entities_eyes entities_eyes_trans mekanism_flame",
    "gbuffers_skybasic": "sky_basic sky_basic_color",
    "gbuffers_skytextured": "sky_textured sky_textured_color",
    "gbuffers_clouds": "clouds clouds_sodium",
    "gbuffers_terrain_solid": "terrain_solid",
    "gbuffers_terrain_cutout": "terrain_cutout",
    "gbuffers_water": "terrain_translucent",
    "gbuffers_block": "moving_block block_entity block_entity_bright block_entity_diffuse ie_compat",
    "gbuffers_entities": "entities_alpha entities_solid entities_solid_diffuse entities_solid_bright entities_cutout entities_cutout_diffuse",
    "gbuffers_entities_translucent": "entities_translucent text_bg text text_intensity",
    "gbuffers_hand": "hand_cutout hand_cutout_bright hand_cutout_diffuse hand_text hand_text_intensity",
    "gbuffers_hand_water": "hand_text_translucent hand_translucent hand_water_bright hand_water_diffuse",
    "gbuffers_lightning": "lightning",
    "gbuffers_particles": "particles",
    "gbuffers_particles_translucent": "particles_trans",
    "gbuffers_weather": "weather",
    "gbuffers_damagedblock": "crumbling",
    "gbuffers_block_translucent": "text_be text_intensity_be be_translucent",
    "gbuffers_beaconbeam": "beacon",
    "gbuffers_armor_glint": "glint",
    "gbuffers_line": "lines",
    "shadow_cutout": "shadow_terrain_cutout",
    "shadow_water": "shadow_translucent",
    "shadow_entities": "shadow_entities_cutout shadow_beacon_beam shadow_text shadow_text_bg shadow_text_intensity ie_compat_shadow mekanism_flame_shadow",
    "shadow_block": "shadow_block",
    "shadow": "shadow_basic shadow_basic_color shadow_tex shadow_tex_color shadow_clouds shadow_lines shadow_leash shadow_particles",
    "shadow_lightning": "shadow_lightning",
}

# latest は 26.2 / 26.3 で増えた変種も含む
LATEST_KEYS = {
    "gbuffers_terrain_solid": "sodium_terrain_solid",
    "gbuffers_terrain_cutout": "sodium_terrain_cutout",
    "gbuffers_water": "sodium_terrain_translucent",
    "shadow_solid": "shadow_sodium_terrain_solid",
    "shadow_cutout": "shadow_sodium_terrain_cutout",
    "shadow_water": "shadow_sodium_terrain_translucent",
    "gbuffers_entities": "entities_solid_glint entities_cutout_glint entities_cutout_glint_armor entities_cutout_glint_special",
    "gbuffers_entities_translucent": "entities_translucent_glint entities_translucent_glint_special",
    "gbuffers_hand": "hand_cutout_glint hand_cutout_glint_diffuse hand_cutout_glint_armor hand_cutout_glint_special",
    "gbuffers_hand_water": "hand_translucent_glint hand_translucent_glint_diffuse hand_translucent_glint_armor hand_translucent_glint_special",
}

FALLBACK = {
    **{f"gbuffers_{p}": "gbuffers_basic" for p in ("line", "textured", "skybasic")},
    **{f"gbuffers_{p}": "gbuffers_textured" for p in ("textured_lit", "skytextured", "clouds", "beaconbeam", "armor_glint", "spidereyes")},
    **{f"gbuffers_{p}": "gbuffers_textured_lit" for p in ("terrain", "entities", "particles", "weather", "hand")},
    **{f"gbuffers_{p}": "gbuffers_terrain" for p in ("terrain_solid", "terrain_cutout", "damagedblock", "block", "water")},
    **{f"gbuffers_{p}": "gbuffers_entities" for p in ("entities_translucent", "lightning")},
    "gbuffers_block_translucent": "gbuffers_block",
    "gbuffers_particles_translucent": "gbuffers_particles",
    "gbuffers_hand_water": "gbuffers_hand",
    **{f"shadow_{p}": "shadow" for p in ("solid", "cutout", "water", "entities", "block")},
    "shadow_lightning": "shadow_entities",
}

# Iris 1.7.6 では非対応の変種と、最初から shadow を要求する変種がある
LEGACY_ABSENT = frozenset("sps hand_text_translucent ie_compat ie_compat_shadow mekanism_flame mekanism_flame_shadow shadow_block shadow_translucent".split())
LEGACY_SHADOW = frozenset("shadow_beacon_beam shadow_entities_cutout shadow_lightning shadow_terrain_cutout shadow_text shadow_text_bg shadow_text_intensity".split())


def consumers(program: str, loader: str) -> list[str]:
    """ローダー・設定で直接のプログラムが無効でも漏らさないよう、fallback の候補をすべて返す"""
    found = []
    legacy = loader == "1.7.6"
    groups = [*KEYS.items(), *LATEST_KEYS.items()] if loader == "latest" else KEYS.items()
    for source, keys in groups:
        for key in keys.split():
            if legacy and key in LEGACY_ABSENT:
                continue
            current = "shadow" if legacy and key in LEGACY_SHADOW else source
            while current:
                if current == program:
                    found.append(key)
                    break
                current = FALLBACK.get(current)
    return sorted(found)
