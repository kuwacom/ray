/* RENDERTARGETS: 13 */
layout(location = 0) out vec4 outRain;

void main() {
    // 粒のない画素に前フレームの雨や TAA 履歴を残さない
    outRain = vec4(0.0);
}
