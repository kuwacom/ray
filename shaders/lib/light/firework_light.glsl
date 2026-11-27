/*
 * 花火の一時的な点光源 (light モジュール)
 * 光るパーティクル (バニラがライトマップ最大で描く自己発光の粒。花火の火花が大半) の平均の位置と色から点光源を 1 つ作る
 *   1. gbuffers_particles_translucent の頂点が 4 頂点に 1 回 fireworkAccAdd で位置と色を足す
 *      GPU に来た粒は画面外にクリップされても加算する。MC 26.1 はその前に CPU 側で粒を視錐台カリングするため、投入されない花火は取得できない
 *   2. 次のフレームの begin が updateFireworkLight で平均を取り、粒の数に応じた強さの光にして置く
 *   3. 光源としての花火 (evalFireworkLight) を deferred30 が地面・壁の拡散と鏡面、composite2 が水・ガラスの鏡面と水の内散乱に、
 *      composite19 が空気と霧の内散乱 (evalFireworkGlow) に足す
 * 遮蔽はオーバーワールドのスカイライト (屋根の下・洞窟) と、deferred30・composite2 が着色点から花火へ辿るボクセルのレイ (firework_shadow.glsl、LIGHT_SHADOWS)
 * スカイライトだけでは壁や丘の裏で開いた花火が裏側も照らし、水面に光の柱を落としていた
 * ビンには入れない (到達距離が 100 ブロック近くあり、数千のビンに登録されて光源の影の選び方が変わる。試すと花火のある時 +3 ms)
 * 同時に上がった花火も 1 つの光にまとめる (色と位置は重みの平均)
 */
#ifndef LIGHT_FIREWORK_LIGHT_GLSL
#define LIGHT_FIREWORK_LIGHT_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/dimension.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/phase.glsl"
//@include "/lib/common/shading_types.glsl"
//@include "/lib/buffers/firework_light.glsl"

// 固定小数点の倍率。位置は多数の粒の平均なので 1/2 ブロックで足り、和が int に収まる粒の数を稼ぐ (約 13 万粒)
const float FIREWORK_ACC_POS_SCALE = 2.0;
const float FIREWORK_ACC_WEIGHT_SCALE = 32.0;
const float FIREWORK_ACC_COLOR_SCALE = 255.0;

// 光る粒の重みの和がこれより少ない時は光にしない (エンドロッドやトーテムの数粒、発光イカの粒を拾わない)
const float FIREWORK_LIGHT_MIN_SPARKS = 12.0;
// 小さな玉の花火 1 発 (火花と尾で約 150 粒) を強さ 1 とする。大きな玉や同時の打ち上げは頭打ちで最大 2 倍
const float FIREWORK_LIGHT_FULL_SPARKS = 150.0;
const float FIREWORK_LIGHT_GAIN_MAX = 2.0;
/*
 * 強さ 1 の放射強度。実物の玉 (照明弾 1 本 M127A1 が 9 万 cd で、玉はその桁) を観客の距離 (100-300 m) で見た地面の照度
 * (1-4 lx、満月 0.05-0.3 lx の数倍から数十倍) を、バニラの花火の開く 30-40 ブロック下で出す値
 * 実物の cd のまま (10 万 cd、照度 1 は約 8200 lx なので 1e5 / 8200 / 2^-8.5 = 4400) では、開く距離が実物の 1/5 ほどなので
 * 地面が 25 倍明るく、暗さに慣れた露出で地面も霧の暈も白く飛んだ
 * 現実の光の比 (灯りの段 -8.5) で約 3600 cd、40 ブロック下で約 2.2 lx (満月 MOON_ILLUMINANCE の約 8 倍)
 * 以前の 20 (満月と同じくらい) では水面の鏡面 (フレネル 2%) にすると見えなかった
 */
const float FIREWORK_LIGHT_INTENSITY = 160.0 * PHYSICAL_BLOCKLIGHT;
/*
 * 現実の光の比を使わない時 (PHYSICAL_LIGHT_ACTIVE なし) は灯りが太陽に比べて 2^8.5 倍明るい (constants.glsl)。
 * 昼の花火が日なたを照らさないよう、太陽の高さ (sin) が x -> y で現実の比 (FIREWORK_LIGHT_DAY_RATIO) へ下げる
 */
const vec2 FIREWORK_LIGHT_DAY_SUN = vec2(-0.1, 0.1);
const float FIREWORK_LIGHT_DAY_RATIO = exp2(-8.5);
// 火花が広がる球の半径 (ブロック)。真下の地面だけが点で強く照らされないように距離に足す
const float FIREWORK_LIGHT_RADIUS = 5.0;
// 粒の数の揺れ (バニラの点滅する花火) で光がちらつき過ぎないように均す時定数 (秒)
const float FIREWORK_LIGHT_SMOOTH_TIME = 0.06;
// これより暗くなったら光を消す (強さ 1 に対する割合)
const float FIREWORK_LIGHT_CUTOFF = 0.01;
// 地面を照らす面のスカイライトの範囲 (0-1)。屋根の下・洞窟は照らさない
const vec2 FIREWORK_LIGHT_SKYLIGHT = vec2(0.5, 0.95);
/*
 * 空気の散乱係数の下限 (1/ブロック)。晴れた夜は霧が薄く、火薬の煙に当たって色付いて光る暈をこの濃さで近似する
 * 視程 25 km の空気 (Koschmieder 3.9 / 視程) くらい。0.001 (視程 4 km) では強さを上げた光で空が一面に花火の色になった
 */
const float FIREWORK_SMOKE_SCATTER = 1.5e-4;
// 鏡面で火花の像を別に出すときは、玉全体のローブを淡い光の柱としてだけ残す
const float FIREWORK_MIRROR_LOBE_SCALE = 0.125;

#ifdef SSBO_FIREWORK_LIGHT_WRITE
// 光る粒 1 つ (4 頂点に 1 回呼ぶ)。weight: 粒の不透明度 (消えかけの火花ほど弱い)
void fireworkAccAdd(vec3 playerPos, vec3 linearColor, float weight) {
    int w = int(saturate(weight) * FIREWORK_ACC_WEIGHT_SCALE + 0.5);
    if (w == 0) return;
    ivec3 p = ivec3(round(playerPos * FIREWORK_ACC_POS_SCALE)) * w;
    ivec3 c = ivec3(saturate(linearColor) * FIREWORK_ACC_COLOR_SCALE + 0.5) * w;
    atomicAdd(fireworkLight.acc[0], 1);
    atomicAdd(fireworkLight.acc[1], w);
    atomicAdd(fireworkLight.acc[2], p.x);
    atomicAdd(fireworkLight.acc[3], p.y);
    atomicAdd(fireworkLight.acc[4], p.z);
    atomicAdd(fireworkLight.acc[5], c.x);
    atomicAdd(fireworkLight.acc[6], c.y);
    atomicAdd(fireworkLight.acc[7], c.z);
}

// 前フレームに溜めた粒から今フレームの光を決め、蓄積を空にする (begin の 1 スレッドだけが呼ぶ)
void updateFireworkLight() {
    vec3 prevIntensity = fireworkLight.intensity.rgb;
    // 前フレームの player 空間 -> 今フレーム
    vec3 shift = previousCameraPosition - cameraPosition;
    vec3 pos = fireworkLight.posRadius.xyz + shift;
    vec3 target = vec3(0.0);
    float peak = FIREWORK_LIGHT_INTENSITY * FIREWORK_LIGHT_STRENGTH;
#if !defined PHYSICAL_LIGHT_ACTIVE && defined HAS_SKYLIGHT
    peak *= mix(1.0, FIREWORK_LIGHT_DAY_RATIO, smoothstep(FIREWORK_LIGHT_DAY_SUN.x, FIREWORK_LIGHT_DAY_SUN.y, sin(sunAngle * TAU)));
#endif
    float wq = float(fireworkLight.acc[1]);
    float sparks = wq / FIREWORK_ACC_WEIGHT_SCALE;
    if (sparks > 0.0) {
        vec3 p = vec3(fireworkLight.acc[2], fireworkLight.acc[3], fireworkLight.acc[4]) / (wq * FIREWORK_ACC_POS_SCALE) + shift;
        vec3 c = vec3(fireworkLight.acc[5], fireworkLight.acc[6], fireworkLight.acc[7]) / (wq * FIREWORK_ACC_COLOR_SCALE);
        float k = sparks / FIREWORK_LIGHT_FULL_SPARKS;
        float amount = smoothstep(FIREWORK_LIGHT_MIN_SPARKS, FIREWORK_LIGHT_MIN_SPARKS * 2.0, sparks) * k / (1.0 + k / FIREWORK_LIGHT_GAIN_MAX);
        target = c / max(maxOf(c), 1e-3) * (amount * peak);
        // 光っていなかった時は新しい位置へ飛ぶ。光っている間は位置も均す (別の花火が加わった時に光が跳ばない)
        pos = fireworkLight.posRadius.w > 0.0 ? mix(pos, p, 0.5) : p;
    }
    float blend = 1.0 - exp(-frameTime / FIREWORK_LIGHT_SMOOTH_TIME);
    vec3 intensity = mix(prevIntensity, target, blend);
    bool lit = maxOf(intensity) > FIREWORK_LIGHT_CUTOFF * peak;
    fireworkLight.posRadius = vec4(pos, lit ? FIREWORK_LIGHT_RADIUS : 0.0);
    fireworkLight.intensity = vec4(lit ? intensity : vec3(0.0), 0.0);
    for (int i = 0; i < FIREWORK_ACC_COUNT; i++) fireworkLight.acc[i] = 0;
}
#endif

bool hasFireworkLight() { return fireworkLight.posRadius.w > 0.0; }

/*
 * 光源としての花火 (手持ち光源の evalHandLight と同じ形)。skylight: ライトマップのスカイライト (0-1)
 * 見かけの半径は火花の球の半径で、鏡面のローブを広げて水面に映る光を玉の大きさにする (波の法線で縦に伸びて光の柱になる)
 */
LightSample evalFireworkLight(vec3 playerPos, float skylight) {
    vec3 toLight = fireworkLight.posRadius.xyz - playerPos;
    float d2 = dot(toLight, toLight);
    float d = sqrt(d2);
    float r = fireworkLight.posRadius.w;
#ifdef HAS_SKYLIGHT
    float sky = smoothstep(FIREWORK_LIGHT_SKYLIGHT.x, FIREWORK_LIGHT_SKYLIGHT.y, skylight);
#else
    // スカイライトがない面を屋根の下とみなすと、ネザーや旧版の End では直接光が消える
    const float sky = 1.0;
#endif
    LightSample s;
    s.direction = toLight / max(d, 1e-2);
    s.angularSize = atan(r, max(d, 1e-2));
    s.irradiance = fireworkLight.intensity.rgb * (sky / (d2 + r * r));
    return s;
}

/*
 * 視線 (dir, 長さ dist) に沿った内散乱。手持ち光源の暈 (composite19 の handLightGlow) と同じ逆二乗の解析積分で、
 * 火花の球の半径を距離に足して光源のすぐ近くで発散させない。scatterCoeff: カメラの位置の霧の散乱係数
 */
vec3 evalFireworkGlow(vec3 dir, float dist, vec3 scatterCoeff) {
    vec3 lightPos = fireworkLight.posRadius.xyz;
    float r = fireworkLight.posRadius.w;
    float t0 = dot(lightPos, dir);
    float h2 = max(dot(lightPos, lightPos) - t0 * t0, 0.0);
    float a = sqrt(h2 + r * r);
    float along = (atan((dist - t0) / a) - atan(-t0 / a)) / a;
    return fireworkLight.intensity.rgb * max(scatterCoeff, vec3(FIREWORK_SMOKE_SCATTER)) * (along * PHASE_ISOTROPIC);
}

#endif
