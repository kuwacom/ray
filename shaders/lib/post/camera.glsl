/*
 * 物理カメラ (薄レンズ) のボケ半径と絞り形状 (post モジュール)
 * 焦点距離は FOV とセンサー高さから求めるので、望遠鏡やスプリントの FOV 変化でボケの量も物理的に変わる
 */
#ifndef POST_CAMERA_GLSL
#define POST_CAMERA_GLSL

//@include "/lib/settings.glsl"
//@include "/lib/common/constants.glsl"
//@include "/lib/common/uniforms.glsl"
//@include "/lib/buffers/frame_data.glsl"
//@include "/lib/post/lens_presets.glsl"
//@include "/lib/post/post_constants.glsl"
//@include "/lib/post/camera_exposure.glsl"
//@include "/lib/post/telescope.glsl"

/*
 * ピントを合わせる距離 (ブロック): composite25 が前フレームに平滑化して書いた値
 * setup は 0 を書く。Iris は setup にカスタム uniform を渡さないので、設定の値 (DOF_MANUAL_FOCUS) で始める分はここで補う
 */
float cameraFocusDistance() {
    return frameData.focusDistance > 0.0 ? frameData.focusDistance : optDofManualFocus;
}

// 焦点距離 (mm)。gbufferProjection[1][1] = 1 / tan(縦 FOV / 2)
float cameraFocalLength() {
    return 0.5 * DOF_SENSOR_HEIGHT * gbufferProjection[1][1];
}

/*
 * 露出がカメラの時の設定の F 値 (M と A)。レンズプリセットの開放 F 値より開かない
 * 絞りの無いレンズは開放 F 値のまま (明るさはシャッター速度と ISO で決める)
 */
float cameraSetFNumber() {
#if defined LENS_TELESCOPE
    // 望遠鏡は口径が固定で絞りが無い。F 値は焦点距離 (倍率) とともに変わり、倍率 2 倍で 2 段暗い
    return telescopeExposureFNumber(cameraFocalLength());
#elif defined LENS_FIXED_APERTURE
    return LP_F_OPEN;
#else
    return max(optFNumber, LP_F_OPEN);
#endif
}

/*
 * 露出がカメラの時の F 値。露出の明るさと被写界深度・レンズの効果に同じ値を使う
 * P・S は composite25 が自動で決めた値 (前のフレーム。DoF は composite25 より前に走る)
 */
float cameraFNumber() {
#if defined EXPOSURE_CAMERA_AE && (EXPOSURE_MODE == 4 || EXPOSURE_MODE == 6)
    float n = frameData.postParams[CAMERA_AE_PARAM].y;
    return n > 0.0 ? n : cameraSetFNumber();
#else
    return cameraSetFNumber();
#endif
}

// 低速限界の「自動」に使う 35mm 判換算の焦点距離 (mm)。中判・大判の実焦点距離のままだと 1/焦点距離 が速すぎる
float cameraFocalLength35() {
    return cameraFocalLength() * DOF_SENSOR_HEIGHT_FULL / DOF_SENSOR_HEIGHT;
}

/*
 * 絞り (入射瞳) の直径 (mm)
 * 0: ボケの量 (DOF_STRENGTH)。センサーに比例させて F 値を保つ (フルサイズでは FOV に依らず一定の径)
 * 1: レンズプリセットの開放 F 値, 2: 指定の F 値 (どちらも焦点距離 / F 値なので FOV で変わる)
 * 絞りの無いレンズ (Hologon の固定 F8) は設定に依らず開放 F 値
 * 露出がカメラの時は絞りの決め方に依らず露出の F 値 (cameraFNumber)
 */
float cameraApertureDiameter() {
#if defined LENS_TELESCOPE
    return TELESCOPE_DIAMETER;
#elif defined LENS_FIXED_APERTURE
    return cameraFocalLength() / LP_F_OPEN;
#elif defined EXPOSURE_CAMERA
    return cameraFocalLength() / cameraFNumber();
#elif DOF_APERTURE_MODE == 1
    return cameraFocalLength() / LP_F_OPEN;
#elif DOF_APERTURE_MODE == 2
    return cameraFocalLength() / DOF_F_NUMBER;
#else
    return DOF_APERTURE_DIAMETER * optDofStrength * (DOF_SENSOR_HEIGHT / DOF_SENSOR_HEIGHT_FULL);
#endif
}

/*
 * ボケ半径の上限 (px)。遠景のボケ (画面比) は c / センサー高さ = A / (2 s tan(FOV/2)) で絞り径 A に比例するので、
 * A が既定の何倍かで上限を広げる。既定 (と、それより絞った設定) では FOV に依らず DOF_MAX_RADIUS のまま
 */
float dofMaxRadius() {
    float scale = cameraApertureDiameter() / DOF_APERTURE_REFERENCE;
    return DOF_MAX_RADIUS * clamp(scale, 1.0, DOF_MAX_RADIUS_SCALE) * viewHeight;
}

/*
 * 符号付きのボケ半径 (ピクセル)。負 = 焦点より手前 (前ボケ), 正 = 奥 (後ボケ)
 * 薄レンズ: c = A * f * (d - s) / (d * (s - f)) (センサー上の直径, mm)
 * dist / focus はブロック (= m)
 */
const float CAMERA_BLOCK_TO_MM = 1000.0;
const float CAMERA_MIN_DIST_RATIO = 1.01; // 距離は焦点距離のこの倍以上にして、(s - f) と (d * (s - f)) を 0 にしない

float circleOfConfusion(float dist, float focus) {
#ifdef LENS_TELESCOPE
    /*
     * 望遠鏡はピントを合わせず無限遠に置く。空の深度 (dof.fsh・final.fsh が far の 4 倍に置く) に合わせ、天体と空のボケを 0 にする。
     * 手前の物はほぼ c = D f / d でぼける (前ボケ)。オートフォーカスの距離は使わない
     */
    focus = far * 4.0;
#endif
    float f = cameraFocalLength();
    float s = max(focus * CAMERA_BLOCK_TO_MM, f * CAMERA_MIN_DIST_RATIO);
    float d = max(dist * CAMERA_BLOCK_TO_MM, f * CAMERA_MIN_DIST_RATIO);
    float c = cameraApertureDiameter() * f * (d - s) / (d * (s - f));
    float radiusPx = 0.5 * c / DOF_SENSOR_HEIGHT * viewHeight;
    float maxRadius = dofMaxRadius();
    return clamp(radiusPx, -maxRadius, maxRadius);
}

/*
 * レンズの F 値。被写界深度の絞り径から出し、プリセットの開放 F 値より明るくはしない
 * フレアの形 (絞りの大きさ) と、開放で強まる収差の強さに使う
 */
float lensFNumber() {
    return clamp(cameraFocalLength() / max(cameraApertureDiameter(), 1e-3), LP_F_OPEN, LENS_F_MAX);
}

// 開放の度合い (DOF_STRENGTH 0.5 の F 値で 1)。開放ほど強くなる収差 (球面収差・軸上色収差) に掛ける
float lensApertureFactor() {
    return clamp(LENS_F_REFERENCE / lensFNumber(), 0.3, 1.6);
}

/*
 * 絞り羽根 N 枚の多角形の、角度 theta 方向の半径 (内接円 = cos(pi/N), 頂点 = 1)
 * 円板のサンプル点をこの比で縮めると多角形のボケになる。羽根の枚数と丸みはレンズプリセットで決まる
 */
float apertureShape(float theta) {
#if LENS_BLADES > 0
    const float blades = float(LENS_BLADES);
    const float segment = TAU / blades;
    float a = theta - DOF_BLADE_ROTATION;
    float local = a - segment * floor(a / segment + 0.5);
    float polygon = cos(PI / blades) / cos(local);
    return mix(polygon, 1.0, LP_BLADE_ROUNDNESS);
#else
    return 1.0;
#endif
}

#endif
