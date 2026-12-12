/*
  ローダーの能力 (CAP_*) と、本体が見る機能 (FX_*)。tools/gen_capabilities.py が tools/capabilities.py から生成する (手で編集しない)
  本体は FX_* だけを見る。MC_VERSION / IRIS_VERSION / MAX_COLOR_BUFFERS はこのファイルの外で使わない
  値なしの define は Iris がブール設定と見なすので、値 1 で定義する。無い環境では未定義のまま (能力なし) になる
*/
#ifndef SETTINGS_CAPABILITIES_GLSL
#define SETTINGS_CAPABILITIES_GLSL

//@include "/lib/settings/light.glsl"
//@include "/lib/settings/surface.glsl"
//@include "/lib/settings/sky.glsl"

// shadow_entities / shadow_block のプログラムが読まれる。無い環境: Iris 1.8 未満と Oculus。エンティティとブロックエンティティも shadow に来る
#if defined IRIS_VERSION && IRIS_VERSION >= 10800
#define CAP_SHADOW_ENTITIES 1
#endif

// gbuffers_lightning のプログラムが読まれる。無い環境: Oculus (雷は gbuffers_entities で描かれる)
#if defined IRIS_VERSION
#define CAP_LIGHTNING_PROGRAM 1
#endif

// 花火の火花が半透明のパーティクル (gbuffers_particles_translucent) で描かれる。無い環境: MC 26.1 より前 (火花は gbuffers_particles で描かれる)
#if defined MC_VERSION && MC_VERSION >= 260100
#define CAP_SPARKS_TRANSLUCENT 1
#endif

// 線の幅が頂点属性として渡る。無い環境: 古い版では線の幅が描画状態で決まる
#if defined MC_VERSION && MC_VERSION >= 12111
#define CAP_VERTEX_LINE_WIDTH 1
#endif

// entity.properties の minecraft:current_player で自分が見分けられる。無い環境: Iris 1.8 未満と Oculus。自分も他のプレイヤーと同じ minecraft:player で描かれる
#if defined IRIS_VERSION && IRIS_VERSION >= 10800
#define CAP_CURRENT_PLAYER_ID 1
#endif

// 地形はすべて shadow_solid / shadow_cutout / shadow_water で描かれ、shadow には来ない。無い環境: Iris 1.11 未満と Oculus。shadow に地形が来ることがある
#if defined IRIS_VERSION && IRIS_VERSION >= 11100
#define CAP_SHADOW_TERRAIN_PROGRAMS 1
#endif

// パックの射影と深度を書き換えて reversed-Z で描く。無い環境: MC 26.1 以前、または MC 26.2 の Iris 1.11.4 未満。パックを forward-Z で描く
#if defined MC_VERSION && MC_VERSION >= 260200 && defined IRIS_VERSION && IRIS_VERSION >= 11104
#define CAP_REVERSED_Z 1
#endif

// 間接 dispatch の前に GL_COMMAND_BARRIER_BIT を発行する。無い環境: Iris 1.11.2 未満または Oculus。雨のパスは直接 dispatch して早期終了する
#if defined IRIS_VERSION && IRIS_VERSION >= 11102
#define CAP_INDIRECT_DISPATCH_BARRIER 1
#endif

// エンティティを影とボクセルに描く (遮蔽とエンティティの光源)
#if defined ENTITY_SHADOWS || defined LIGHT_ENTITY_OCCLUSION || defined LIGHT_PLAYER_OCCLUSION || defined ENTITY_LIGHTS
#define FX_ENTITY_VOXEL 1
#endif

// ブロックエンティティを影とボクセルに描く
#if defined BLOCK_ENTITY_SHADOWS || defined LIGHT_ENTITY_OCCLUSION || defined ENTITY_LIGHTS
#define FX_BLOCK_ENTITY_VOXEL 1
#endif

// shadow のプログラムに地形以外 (プレイヤー・エンティティ・ブロックエンティティ) が来る。地形用の処理を地形だけに閉じる
#if !defined CAP_SHADOW_ENTITIES
#define FX_SHADOW_NON_TERRAIN 1
#endif

// shadow のプログラムに地形が来うる。地形用の処理 (ボクセル化・水の列・色付き影) を shadow にも入れる
#if !defined CAP_SHADOW_TERRAIN_PROGRAMS
#define FX_SHADOW_FALLBACK_TERRAIN 1
#endif

// 雷を gbuffers_entities でも扱う (gbuffers_lightning が読まれない環境)
#if !defined CAP_LIGHTNING_PROGRAM
#define FX_LIGHTNING_IN_ENTITIES 1
#endif

// 花火の火花の発光と花火の光を gbuffers_particles でも扱う (火花が不透明のパーティクルで来る環境)
#if !defined CAP_SPARKS_TRANSLUCENT
#define FX_SPARKS_IN_PARTICLES 1
#endif

// gbuffers_line で頂点ごとの線の幅を使う
#if defined CAP_VERTEX_LINE_WIDTH
#define FX_VERTEX_LINE_WIDTH 1
#endif

// 自分を current_player の ID ではなく、プレイヤーの ID と目の位置からの距離で見分ける
#if !defined CAP_CURRENT_PLAYER_ID
#define FX_SELF_BY_DISTANCE 1
#endif

// 水面の深度がラスタライズの深度以下であることをドライバに伝える
#if !defined CAP_REVERSED_Z
#define FX_WATER_CONSERVATIVE_DEPTH 1
#endif

// 雨のパスの workgroup 数を決め、晴れでは 0 にする
#if defined CAP_INDIRECT_DISPATCH_BARRIER && (RAIN_PARTICLES_MODE == 1 || defined RAIN_SPLASH)
#define FX_RAIN_INDIRECT_DISPATCH 1
#endif

#endif // SETTINGS_CAPABILITIES_GLSL
