// 不透明のシェーダーの出力を増やさず、半透明を描く前に履歴の反対側だけを空ける
/* RENDERTARGETS: 8 */
layout(location = 0) out vec4 outFrameFreeTerrain;

void main() { outFrameFreeTerrain = vec4(0.0); }
