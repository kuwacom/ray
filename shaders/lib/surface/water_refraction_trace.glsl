#ifndef SURFACE_WATER_REFRACTION_TRACE_GLSL
#define SURFACE_WATER_REFRACTION_TRACE_GLSL

//@include "/lib/buffers/slots.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/gbuffer.glsl"
//@include "/lib/common/math.glsl"
//@include "/lib/common/pre_exposure.glsl"
//@include "/lib/common/samplers.glsl"
//@include "/lib/common/transforms.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/common/voxel_space.glsl"
//@include "/lib/common/water.glsl"
//@include "/lib/ids/block_ids.glsl"
//@include "/lib/ids/id_decode.glsl"
//@include "/lib/ids/light_ids.glsl"
//@include "/lib/ids/material_ids.glsl"
//@include "/lib/light/entity_tri.glsl"
//@include "/lib/light/hand_pose.glsl"
//@include "/lib/light/voxel.glsl"
//@include "/lib/light/voxel_read.glsl"
//@include "/lib/settings.glsl"
//@include "/lib/surface/screen_trace.glsl"
//@include "/lib/surface/water_self.glsl"
//@include "/lib/surface/water_shading.glsl"
//@include "/lib/surface/water_voxel_face.glsl"

#ifdef WATER_CHROMATIC_ABERRATION
/*
 * 水の色収差の倍率。赤と青を読む所の、波で曲がった画面上のずれに対する割合 (入射角から色ごとに求める実際の値) に掛ける。
 * 実際の幅のままでは波の縁でも 1 画素に満たないので、実写の波の縁の色の帯 (明るい線の幅の 3〜10 割) に合わせて広げる
 */
const float WATER_CHROMATIC_GAIN = 30.0 * WATER_CHROMATIC_ABERRATION_STRENGTH / 100.0;

/*
 * 面の傾きが少し変わった時に屈折した光線の向きが変わる割合 1 - r cos(入射角) / cos(屈折角) (r = 入る側 / 出る側の屈折率)。
 * 真上から見ると 1 - 1/n で、色ごとの比は 1 / (n (n - 1)) だけ変わるが、浅い角度で見るほど比の差は小さくなる (80 度で 2 割)。
 * 水中から見上げた窓の縁 (屈折角が 90 度に近い所) では逆に大きくなる
 */
vec3 waterTiltDeflection(float cosI, bool below) {
    vec3 r = below ? WATER_IOR_CHANNEL : 1.0 / WATER_IOR_CHANNEL;
    return 1.0 - r * cosI * inversesqrt(max(1.0 - r * r * (1.0 - cosI * cosI), 1e-4));
}
#endif

// 奥の層の不透明度がこれより 1 に近いと、手前の層を割り出す割り算が fp16 の刻みで崩れる (その時は奥がほぼ見えないので手前の a を 0 とみなす)
const float WATER_BEHIND_MAX_ALPHA = 0.99;

/*
 * colortex4 = 手前の層 over 奥の層 (TEX_WATER_BEHIND) から手前の層を割り出し、奥の層を屈折した位置の値 (behindRefr) に差し替える
 * 手前の層は水より後に描かれた物 (雨・パーティクル・WATER_TEXTURE)。屈折させずに残す
 * 奥の層を屈折先の色 (outRefraction) に入れると合成の吸収が水底までの長さで掛かり、浅いガラスまで暗く沈むので、colortex4 の側で入れ替える
 */
vec4 refractBehindLayer(vec4 translucent, vec4 behindHere, vec4 behindRefr) {
    vec4 front = vec4(0.0);
    if (behindHere.a < WATER_BEHIND_MAX_ALPHA) {
        front.a = saturate(1.0 - (1.0 - translucent.a) / (1.0 - behindHere.a));
    }
    front.rgb = max(translucent.rgb - behindHere.rgb * (1.0 - front.a), 0.0);
    return front + behindRefr * (1.0 - front.a);
}

/*
 * 奥の層は水底より手前にあるので、水底の屈折先 (水底の深さで投影した UV) で読むと別の所を読む。水面のすぐ下の氷は、深い海では
 * 水底の屈折先がずっと先 (画面の外・ボクセルの色) になって読めず、沈んだ所が消えていた。屈折した光線をボクセルで辿り、
 * 最初に入る半透明のブロック (氷・ガラス・板ガラス・スライム・ハチミツ) の点を画面へ投影して、そこで奥の層を読む
 * 確かめ方: 深い海に半分浸かった氷と沈んだ氷を水の上から斜めに見て、水の中の部分が見え、波で揺れるか
 * 戻り値 1 = 当たり (hitPlayer), 0 = 先に形のあるブロック (水底) に入った, 2 = maxDist までに無い, -1 = ボクセルの範囲外
 */
const float WATER_BEHIND_TRACE_DISTANCE = 16.0;  // 奥の層を探す最大距離 (ブロック)。これより深いガラスは水底の屈折先で読む
const int WATER_BEHIND_TRACE_STEPS = 48;         // 斜めの光線は 1 ブロックで 3 セルまで通る
const float WATER_BEHIND_HIT_INSET = 0.02;       // 当たりの面からセルの内側へ入れる長さ (投影した画素がそのブロックの面に乗るように)

bool isWaterBehindLayerBlock(int id) {
    return isTintBlock(id) && id != BLOCK_WATER && id != BLOCK_WATER_FLOWING;
}

int traceWaterBehindLayer(vec3 surfPlayer, vec3 dir, float maxDist, out vec3 hitPlayer) {
    hitPlayer = surfPlayer;
    vec3 o = playerToVoxel(surfPlayer + dir * (0.02 + length(surfPlayer) * 0.002));
    ivec3 cell = ivec3(floor(o));
    if (!isInVoxelVolume(cell)) return -1;
    ivec3 stepDir = ivec3(greaterThanEqual(dir, vec3(0.0))) * 2 - 1;
    vec3 tDelta = 1.0 / max(abs(dir), vec3(1e-7));
    vec3 fr = o - vec3(cell);
    vec3 tMax = mix(fr, 1.0 - fr, vec3(greaterThan(stepDir, ivec3(0)))) * tDelta;
    float tEnter = 0.0;
    for (int i = 0; i < WATER_BEHIND_TRACE_STEPS; i++) {
        if (tEnter >= maxDist) return 2;
        int id = unpackVoxelBlockId(readVoxelBlock(cell));
        float tLeave = minOf(tMax);
        if (isWaterBehindLayerBlock(id)) {
            // 板ガラスはセルの中ほどにあるので、セルを通る区間の中点
            bool pane = id == BLOCK_GLASS_PANE || (id >= BLOCK_STAINED_GLASS_PANE && id < BLOCK_STAINED_GLASS_PANE + 16);
            float t = pane ? 0.5 * (tEnter + tLeave) : min(tEnter + WATER_BEHIND_HIT_INSET, tLeave);
            hitPlayer = voxelToPlayer(o + dir * t);
            return 1;
        }
        if (isVoxelOpaque(id) || isShapeBlock(id)) return 0;
        tEnter = tLeave;
        if (tMax.x == tLeave) { cell.x += stepDir.x; tMax.x += tDelta.x; }
        else if (tMax.y == tLeave) { cell.y += stepDir.y; tMax.y += tDelta.y; }
        else { cell.z += stepDir.z; tMax.z += tDelta.z; }
        if (!isInVoxelVolume(cell)) return -1;
    }
    return 2;
}

/*
 * 辿る前の見積もり: 奥の層 (TEX_WATER_BEHIND の a) がその画素・水底の屈折先・屈折した光線の画面上の線のどこにも無ければ、
 * 辿っても当たらない (当たる点はその線の上で、そこに奥の層が描かれている)。奥の層の無い水の画素は辿りを飛ばし、海だけの画面は辿らない
 * 線の上は間引いて読み (位置を画素ごと・フレームごとにずらす)、細い板ガラスなどを見落とす画素は TAA でならされる
 */
const int WATER_BEHIND_PROBE_TAPS = 10;
const float WATER_BEHIND_PROBE_NEAR = 0.1;  // 画面へ投影できる最も近い点 (ブロック)。カメラの後ろへ伸びる線を手前で止める

bool waterBehindLayerNearby(vec3 surfView, vec3 dir, float maxDist, vec2 floorUv, vec2 uv, float dither) {
    if (textureLod(TEX_WATER_BEHIND, uv, 0.0).a > 0.0 || textureLod(TEX_WATER_BEHIND, floorUv, 0.0).a > 0.0) return true;
    vec3 endView = surfView + playerToViewDir(dir) * maxDist;
    if (endView.z > -WATER_BEHIND_PROBE_NEAR) {
        float s = (-WATER_BEHIND_PROBE_NEAR - surfView.z) / (endView.z - surfView.z);
        endView = mix(surfView, endView, clamp(s, 0.0, 1.0));
    }
    vec2 delta = viewToScreen(endView).xy - uv;
    vec2 room = mix(uv, 1.0 - uv, step(0.0, delta));
    vec2 reach = room / max(abs(delta), vec2(1e-6));
    delta *= min(1.0, min(reach.x, reach.y));
    for (int i = 0; i < WATER_BEHIND_PROBE_TAPS; i++) {
        if (textureLod(TEX_WATER_BEHIND, uv + delta * ((float(i) + dither) / float(WATER_BEHIND_PROBE_TAPS)), 0.0).a > 0.0) return true;
    }
    return false;
}

#if WATER_REFRACTION >= 1 && WATER_REFRACTION_MODE == 2
// UV を引き直さずに済むよう、0〜1 (2^-31 未満は 0) の float のビットを fp16 の正規数 2 つに分ける
// 通常の経路長は非負なので a の符号が未解決の印、b の符号が画面の当たりの有無
const uint WATER_REFRACT_UV_MIN_BITS = 0x30000000u;
const uint WATER_REFRACT_UV_MASK = 0x3fffu;
const uint WATER_REFRACT_HALF_NORMAL = 0x0400u;

vec4 pendingWaterRefraction(vec2 screenUv, bool screenValid) {
    uvec2 uvBits = floatBitsToUint(clamp(screenUv, 0.0, 1.0)) & 0x7fffffffu;
    uvec2 bits = max(uvBits, uvec2(WATER_REFRACT_UV_MIN_BITS)) - WATER_REFRACT_UV_MIN_BITS;
    uvec2 high = (bits >> 14u) + WATER_REFRACT_HALF_NORMAL;
    uvec2 low = (bits & WATER_REFRACT_UV_MASK) + WATER_REFRACT_HALF_NORMAL;
    vec4 seed = vec4(unpackHalf2x16(high.x | (high.y << 16u)), unpackHalf2x16(low.x | (low.y << 16u)));
    return vec4(seed.rg, screenValid ? seed.b : -seed.b, -seed.a);
}

#ifdef WATER_REFRACTION_RESOLVE
vec2 pendingWaterRefractionUv(vec4 seed) {
    uint high = packHalf2x16(seed.rg);
    uint low = packHalf2x16(abs(seed.ba));
    uvec2 bits = ((uvec2(high & 0xffffu, high >> 16u) - WATER_REFRACT_HALF_NORMAL) << 14u)
        | (uvec2(low & 0xffffu, low >> 16u) - WATER_REFRACT_HALF_NORMAL);
    return mix(uintBitsToFloat(bits + WATER_REFRACT_UV_MIN_BITS), vec2(0.0), equal(bits, uvec2(0u)));
}
#endif

#ifndef WATER_REFRACTION_RESOLVE
// 1 テクセル幅の突起を、床と同じ厚みの深度標本として複数のレイに広げない
const float WATER_PICKLE_SCREEN_MARGIN = 1.0 / 16.0;

bool traceWaterScreenD(vec2 uv, vec3 surfPlayer, vec3 surfView, vec3 floorPlayer, vec3 refrDir,
                       float d0, float d1, float dist, float dither, out vec2 sUv, out float sPath, out bool voxelShape) {
    vec3 refrViewD = playerToViewDir(refrDir);
    sUv = uv;
    bool sValid = false;
#if WATER_REFRACTION == 2
    vec4 hitD = traceScreenRay(surfView, refrViewD, WATER_REFRACT_D_DISTANCE, WATER_REFRACT_STEPS, dither);
    sValid = hitD.w > 0.5;
    sUv = hitD.xy;
#else
    // 水底が平らだとして、まっすぐ見た水底の高さまで屈折した向きに進めて投影する (外れは下の光線との距離で落とす)
    float depthBelow = d1 >= 1.0 ? WATER_REFRACT_D_DISTANCE : max(surfPlayer.y - floorPlayer.y, 0.0);
    vec3 projected = surfView + refrViewD * min(depthBelow / max(-refrDir.y, 0.05), WATER_REFRACT_D_DISTANCE);
    sValid = projected.z < -near;
    if (sValid) sUv = viewToScreen(projected).xy;
#endif
    sPath = 0.0;
    voxelShape = false;
    sValid = sValid && all(greaterThanEqual(sUv, vec2(0.0))) && all(lessThan(sUv, vec2(1.0)));
    if (sValid) {
        ivec2 st = ivec2(sUv * viewSize());
        float ds = texelFetch(depthtex1, st, 0).r;
        sValid = ds < 1.0 && ds > d0 && !isHandDepth(ds);
        if (sValid) {
            // 画面の点が屈折した光線の上にあるか (投影の平らな水底の仮定が外れた所・手前の物を拾わない)
            vec3 scenePlayer = screenToPlayer(vec3(sUv, ds));
            vec3 rel = scenePlayer - surfPlayer;
            sPath = dot(rel, refrDir);
            vec3 offRay = rel - refrDir * sPath;
            float offRaySq = dot(offRay, offRay);
            sValid = rel.y < WATER_REFRACT_SURFACE_EPS && sPath > 0.0
                && offRaySq < sqr(WATER_REFRACT_D_MATCH * (1.0 + dist * 0.01));
#if defined WATER_VOXEL_FACE_READ && WATER_REFRACTION == 2
            if (sValid && offRaySq > sqr(WATER_PICKLE_SCREEN_MARGIN) && readMaterialId(st) == MAT_EMISSIVE_BLOCK) {
                ivec3 cell = ivec3(floor(playerToVoxel(scenePlayer)));
                // レイから離れた突起は、記録がある範囲で画面外と同じ切り抜き面に当て直す
                int base = waterVoxelFaceCellBase(cell);
                if (base >= 0 && isInVoxelVolume(cell) && fetchVoxelBlockId(cell) == BLOCK_LIGHT_BASE + LIGHT_SEA_PICKLE) {
                    uvec2 face = waterVoxelFace.faces[base].xy;
                    voxelShape = face.x == 0u && face.y != 0u;
                }
            }
#endif
        }
    }
    return sValid;
}
#endif
#endif

#if WATER_REFRACTION >= 1
void traceWaterFallback(vec2 uv, vec3 surfPlayer, vec3 surfView, vec3 V, vec3 refrDir, vec3 flatRefr,
                        bool exitsTop, bool checkHeight, float d0, float d1, float floorDist,
                        float exitDist, vec3 exitOutward, float dither,
                        out vec2 refrUv, out vec3 behindDir, inout float pathLen, out bool skyDirect) {
    refrUv = uv;
    skyDirect = false;
    /*
     * 方式 A: 上から見た水面は、波で曲がった分だけを画面へ写す。平らな水面でも視線は水へ入ると下へ折れ、水底は
     * 画面の下側 (手前) へ大きくずれる。画面の下端ではそのずれが画面の外を指し、映っていない所を描けずに
     * 端の画素を寄せ直した帯が引き伸ばされて縞に並ぶ。平らな水面の分 (見かけの浅さ) は落として水底を
     * 見えている位置のまま波で歪ませ、吸収の経路長だけ屈折した向きの物理的な長さ (水深 / cos) で測る
     * 方式 B: 屈折した向きそのままで写し、画面の端へ近いほどずれを弱める (softClampRefractUv)
     * 水中から見上げた時 (スネルの窓) と側面の水は、どの方式でも屈折した向きそのもの
     */
#if WATER_REFRACTION_MODE == 1
    vec3 bendDir = refrDir;
#else
    vec3 bendDir = checkHeight ? normalize(-V + (refrDir - flatRefr)) : refrDir;
#endif
    vec3 refrView = playerToViewDir(bendDir);
    behindDir = bendDir;
    float heightSign = checkHeight ? 1.0 : exitsTop ? -1.0 : 0.0;
    bool found = false;
#if WATER_REFRACTION == 2
    // 水を出る所が分かった側面は下の板の近似で写す (屈折した向きのまま奥まで辿ると、薄い滝の向こうが厚い水のように大きくずれる)
    if (exitDist <= 0.0) {
        vec4 hit = traceScreenRay(surfView, refrView, WATER_REFRACT_MAX_DISTANCE * 4.0, WATER_REFRACT_STEPS, dither);
        if (hit.w > 0.5 && waterRefractionCandidate(hit.xy, d0, surfPlayer.y, heightSign)) {
            refrUv = hit.xy;
            found = true;
        }
    }
#endif
    if (!found) {
        // 曲げた向きは視線とほぼ同じなので、まっすぐ見た水底までの距離で投影する
        float reach = checkHeight ? floorDist : pathLen;
        vec3 target = surfView + refrView * min(reach, WATER_REFRACT_MAX_DISTANCE);
        if (exitDist > 0.0) {
            /*
             * 側面の水を出た光は出る面で空気へもう一度屈折する (板・柱の水)。平らな面同士なら視線と平行に戻り、
             * 波で傾いた分だけ向きがずれる (薄いプリズム)。奥の物は出た所からその向きに、まっすぐ見た距離の残りだけ進めて写す
             */
            vec3 exitPos = surfPlayer + refrDir * exitDist;
            vec3 exitDir = refract(refrDir, -exitOutward, WATER_IOR);
            if (dot(exitDir, exitDir) < 0.5) exitDir = refrDir;
            float rest = d1 >= 1.0 ? WATER_SKY_PATH : max(floorDist - exitDist, 0.0);
            target = playerToView(exitPos + exitDir * min(rest, WATER_REFRACT_MAX_DISTANCE));
        }
        // 画面の外は描けないので、ずれを画面の内側に収まるまで縮める (端の画素を引き伸ばさない)
        vec2 targetUv = viewToScreen(target).xy;
#if WATER_REFRACTION_MODE == 1
        vec2 tuv = softClampRefractUv(uv, targetUv);
#else
        vec2 tuv = clampRefractUv(uv, targetUv);
#endif
        // 水の外を指したら元の画素の側へ寄せ直す (水際でも少しは歪み、岸の水面より上は拾わない)
        for (int k = 0; k < WATER_REFRACT_RETRY; k++) {
            if (waterRefractionCandidate(tuv, d0, surfPlayer.y, heightSign)) {
                refrUv = tuv;
                found = true;
                break;
            }
            tuv = mix(uv, tuv, 0.5);
        }
        /*
         * 水中から見上げた窓: 屈折した向きは視線より広がり (空の半球が 97 度の窓に縮む)、窓の中ほどから画面の外を指す。
         * 端へ寄せた写しと元の画素への寄せ直しは、屈折していない向き (窓の外側に近い、地平線寄りの空) を読むので、
         * 窓の中が全反射の側より暗くなっていた。空へ抜ける向きで写しが屈折した向きを指せない時は、その向きの空を直接引く
         */
        if (exitsTop && refrDir.y > 0.0) {
            bool shifted = any(greaterThan(abs(refrUv - targetUv), vec2(WATER_SKY_DIRECT_UV)));
            skyDirect = !found || (shifted && textureLod(depthtex1, refrUv, 0.0).r >= 1.0);
        }
    }
    float dr = textureLod(depthtex1, refrUv, 0.0).r;
    if (dr >= 1.0) {
        pathLen = WATER_SKY_PATH;
    } else {
        vec3 refrPlayer = screenToPlayer(vec3(refrUv, dr));
        // 上から見た水面は、水底から水面まで屈折した向きに進む長さ (水深 / cos(屈折角))
        pathLen = checkHeight ? max(surfPlayer.y - refrPlayer.y, 0.0) / max(-flatRefr.y, 0.05)
            : distance(refrPlayer, surfPlayer);
    }
    if (exitDist > 0.0) pathLen = min(pathLen, exitDist);
}
#endif

#ifdef WATER_SELF_REFRACTION
/*
 * 水に入った自分 (lib/surface/water_self.glsl): 屈折した視線を、影のパスで毎フレーム持っている自分の三角形に当てる
 * 自分の水の中の画素は gbuffers_entities_translucent が捨てるので、ここで水底の代わりに描く。色は三角形ごとの平均のアルベドを
 * 当たった点で照らしたもの (水の中の太陽の影・コースティクス・空)。体を描かない一人称では当てない
 * カメラが水の中の時は、水面の上へ屈折した視線を水面より上の体 (半透明の層が捨てた所) に当てる。全反射の画素は
 * 反射した視線を水の中の体に当て、鏡面の映り込み (STORE_SURFACE_MIRROR) に重ねる (画面の像に体が無く、SSR では映らない)
 */
float traceWaterSelf(vec3 surfPlayer, vec3 selfDir, float pathLen, bool below, bool selfMirror,
                     out WaterRefractHit voxelHit, out vec3 selfAlbedo) {
    float selfT = -1.0;
    if (!firstPersonCamera) {
        vec3 eye = getEyePlayerPos();
        vec3 boxT0 = (eye + WATER_SELF_BOX_LO - surfPlayer) / selfDir;
        vec3 boxT1 = (eye + WATER_SELF_BOX_HI - surfPlayer) / selfDir;
        float reach = selfMirror ? WATER_SELF_TRACE_MAX : min(pathLen, WATER_SELF_TRACE_MAX);
        if (max(maxOf(min(boxT0, boxT1)), 0.0) <= min(minOf(max(boxT0, boxT1)), reach)) {
            float tHit;
            uint tri = traceEntityTrianglesClosest(playerToVoxel(surfPlayer), selfDir, 0.0, reach, 0, tHit);
            vec3 hitPlayer = surfPlayer + selfDir * tHit;
            /*
             * 半透明の層が捨てた所だけ描く (同じ判定。捨てずに残した体と二重にならない)
             * 全反射は水面から下へ戻った視線なので、当たるのは水の中の体だけ (判定は要らない)
             */
            bool drawn = selfMirror || (below ? waterSelfHeight(hitPlayer) > 0.0 : waterSelfDepth(hitPlayer) > 0.0);
            if (tri != ENTITY_TRI_NONE && drawn) {
                vec3 n = entityTriNormal(tri);
                vec3 hitNormal = dot(n, selfDir) > 0.0 ? -n : n;
                voxelHit = WaterRefractHit(hitPlayer, hitNormal, ivec3(0), BLOCK_AIR, vec3(0.0), 0.0, 0u);
                selfAlbedo = entityTriAlbedo(tri);
                selfT = tHit;
            }
        }
    }
    return selfT;
}
#endif

#if defined WATER_CHROMATIC_ABERRATION && WATER_REFRACTION >= 1
void applyWaterChromaticAberration(vec2 uv, vec2 screenUv, vec3 surfView, vec3 V, vec3 refrDir, vec3 flatN,
                                  float eta, float d0, float pathLen, bool below, inout vec3 behind) {
    /*
     * 水の色収差: 青は赤より強く曲がるので、屈折先の像が色ごとにずれる。平らな水面で曲がる分 (水底が浅く見える分) のずれは
     * 像全体を一様に色ずれさせるだけなので除き、波の傾きで曲がった分に比例させる。波の縁 (傾きが急に変わる所) で
     * 水底の明るい線や物の縁が青と橙ににじむ (実写の浅瀬の色の多くはこの水面を出る時の屈折で付く)
     * 赤と青だけを、緑の屈折先から波で曲がった画面上のずれの割合だけずらして読み直す。割合は視線の入射角から色ごとに求める
     * (一定の割合だと、浅い角度で見た遠くの水面で実際より 5 倍ほど強くにじんでいた)
     */
    if (screenUv.x >= 0.0) {
        vec3 flatDir = refract(-V, flatN, 1.0 / eta);
        if (dot(flatDir, flatDir) > 0.5) {
            vec3 bentView = playerToViewDir(-V + refrDir - flatDir);
            vec2 bend = viewToScreen(surfView + bentView * min(pathLen, WATER_REFRACT_MAX_DISTANCE)).xy - uv;
            vec3 tilt = waterTiltDeflection(saturate(dot(V, flatN)), below);
            vec2 shift = (tilt.rb / tilt.g - 1.0) * WATER_CHROMATIC_GAIN;
            // 水面より手前の物は拾わない (岸の高さまでは確かめない。ずれは数画素で、composite1 が最適化の打ち切りの際にあるため)
            vec2 uvR = screenUv + bend * shift.x;
            vec2 uvB = screenUv + bend * shift.y;
            if (textureLod(depthtex1, uvR, 0.0).r > d0) behind.r = hdrFromStore(textureLod(colortex0, uvR, 0.0)).r;
            if (textureLod(depthtex1, uvB, 0.0).r > d0) behind.b = hdrFromStore(textureLod(colortex0, uvB, 0.0)).b;
        }
    }
}
#endif

vec4 resolveWaterBehindLayer(ivec2 texel, vec2 uv, vec4 translucent, vec3 surfPlayer, vec3 surfView, vec3 behindDir,
                             vec2 behindUv, float behindW, float d1, float pathLen, float floorDist, float dither, float reflected) {
    if (behindDir != vec3(0.0)) {
        float layerReach = d1 >= 1.0 ? WATER_BEHIND_TRACE_DISTANCE : max(pathLen, floorDist) + 1.0;
        float traceDist = min(layerReach, WATER_BEHIND_TRACE_DISTANCE);
        if (!waterBehindLayerNearby(surfView, behindDir, traceDist, behindUv, uv, dither)) {
            // どこにも奥の層が無いので、読んでも 0。辿らない
            behindW = 0.0;
        } else {
            vec3 layerPlayer;
            int layerHit = traceWaterBehindLayer(surfPlayer, behindDir, traceDist, layerPlayer);
            vec2 layerUv = viewToScreen(playerToView(layerPlayer)).xy;
            if (layerHit == 1 && all(greaterThan(layerUv, vec2(0.0))) && all(lessThan(layerUv, vec2(1.0)))) {
                behindUv = layerUv;
                behindW = 1.0;
            } else if (layerHit == 1 || layerHit == -1) {
                // ボクセルの範囲外・画面の外は屈折させずに重ねる (読む所が無くて消えるよりよい)
                behindUv = uv;
                behindW = 1.0;
            } else if (layerHit == 0 || layerReach <= WATER_BEHIND_TRACE_DISTANCE) {
                // 水底までに半透明のブロックが無い。水底の屈折先の奥の層は別の所のもの (読むと水の中に無い氷が出る)
                behindW = 0.0;
            }
            // 2 で水底が探す距離より深い時は、水底の屈折先で読む (水底に置いた深いガラス)
        }
    }
    /*
     * 屈折先が水の画素でない (水の手前のガラスの画素) 時は読まない。そこの TEX_WATER_BEHIND には水より後に描かれた手前のガラスも入っていて、
     * 読むと手前のガラスの写しが水面にずれて出る (水面に乗せたガラスの縁の外にもう 1 つ色の塊が出ていた)
     */
    if (behindW > 0.0) {
        vec3 nB;
        vec2 lmB;
        int matB;
        decodeTranslucentData(texelFetch(colortex5, clamp(ivec2(behindUv * viewSize()), ivec2(0), ivec2(viewSize()) - 1), 0), nB, lmB, matB);
        if (matB != MAT_WATER) behindW = 0.0;
    }
    vec4 behindRefr = behindW > 0.0 ? textureLod(TEX_WATER_BEHIND, behindUv, 0.0) * behindW : vec4(0.0);
    behindRefr = behindRefr * (1.0 - reflected) + vec4(0.0, 0.0, 0.0, reflected);
    return refractBehindLayer(translucent, texelFetch(TEX_WATER_BEHIND, texel, 0), behindRefr);
}

#endif
