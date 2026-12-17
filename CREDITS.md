# Credits

## 流用コード

なし

## 手法の出典 (独自実装したもの)

| 手法 | 出典 | 使用箇所 |
|---|---|---|
| 3D DDA (光源の遮蔽と透過ブロックの光路のボクセル走査) と、バニラの形の雲の空の区画・マスの飛ばし (xz の 2 軸の DDA) | Amanatides & Woo, "A Fast Voxel Traversal Algorithm for Ray Tracing", Eurographics 1987 | `lib/light/trace.glsl`、`lib/surface/glass_trace.glsl`、`lib/sky/cloud_march.glsl` |
| カメラ中心で 1 段ごとに倍の大きさのセルを同じ数だけ重ねる格子 (窓の外のライトビンの段) | Tanner, Migdal & Jones, "The Clipmap: A Virtual Mipmap", SIGGRAPH 1998 | lib/light/far_lights.glsl, program/light/light_bins.csh |
| void-and-cluster ブルーノイズ | Ulichney, "The void-and-cluster method for dither array generation", SPIE 1993 | tools/gen_blue_noise.py |
| PCG ハッシュ | Jarzynski & Olano, "Hash Functions for GPU Rendering", JCGT 2020 | lib/common/noise.glsl |
| Interleaved Gradient Noise | Jimenez, "Next Generation Post Processing in Call of Duty: Advanced Warfare", SIGGRAPH 2014 | lib/common/noise.glsl |
| R2 低食い違い列 | Roberts, "The Unreasonable Effectiveness of Quasirandom Sequences", 2018 | lib/common/noise.glsl |
| 八面体法線エンコード | Cigolle et al., "A Survey of Efficient Representations for Independent Unit Vectors", JCGT 2014 | lib/common/encoding.glsl |
| 正規直交基底 | Duff et al., "Building an Orthonormal Basis, Revisited", JCGT 2017 | lib/common/math.glsl |
| 球面調和の放射照度 | Ramamoorthi & Hanrahan, "An Efficient Representation for Irradiance Environment Maps", SIGGRAPH 2001 | lib/sky/sh.glsl |
| 窓付き逆二乗減衰 | Karis, "Real Shading in Unreal Engine 4", SIGGRAPH 2013 | lib/light/block_data.glsl |
| 画素より細い物の最小の幅 (幅を画素に広げ、広げた比で明るさを割る) | Persson, "Phone-wire AA", humus.name 2011 | lib/surface/particle_glow.glsl |
| 一様な媒質の点光源の単散乱 (逆二乗の視線積分を atan で閉じる) | Sun, Ramamoorthi, Narasimhan & Nayar, "A Practical Analytic Single Scattering Model for Real Time Rendering", SIGGRAPH 2005 | lib/light/firework_light.glsl |
| 黒体放射の近似色 | Tanner Helland の近似式 | lib/common/color.glsl |
| Light Propagation Volumes | Kaplanyan & Dachsbacher, I3D 2010 | lib/light/floodfill.glsl, program/light/floodfill.csh |
| 大気散乱 LUT (透過率・多重散乱・SkyView) | Hillaire, "A Scalable and Production Ready Sky and Atmosphere Rendering Technique", EGSR 2020 | lib/sky/atmosphere.glsl, program/sky/transmittance_lut.csh, multiscatter_lut.csh, skyview_lut.csh |
| 薄明の空 (オゾンの Chappuis 吸収による天頂の青、成層圏のエアロゾルによる紫の光) | Hulburt, "Explanation of the Brightness and Color of the Sky, Particularly the Twilight Sky", JOSA 1953 / Lange, Rozanov, von Savigny, "Revisiting the question 'Why is the sky blue?'", ACP 2023 / Lee & Hernández-Andrés, "Measuring and modeling twilight's purple light", Applied Optics 2003 | lib/sky/atmosphere.glsl, program/sky/skyview_lut.csh |
| HDR のバッファの pre-exposure (前のフレームの露出を掛けて fp16 に持ち、読む時に戻す) | Lagarde & de Rousiers, "Moving Frostbite to Physically Based Rendering 3.0", SIGGRAPH 2014 Course | lib/common/pre_exposure.glsl |
| 大気の物理モデル | Bruneton, "A Qualitative and Quantitative Evaluation of 8 Clear Sky Models", TVCG 2017 | lib/sky/atmosphere.glsl |
| 体積雲と霧の散乱 (多重散乱近似。霧の係数は一様な板のモンテカルロの参照解への当てはめ) | Wrenninge et al., "Oz: The Great and Volumetric", SIGGRAPH 2013 Talks | lib/sky/cloud_lighting.glsl, lib/sky/fog.glsl |
| 積雲のこぶの陰影 (不透明な芯・光源方向の近くの光学的深さで多重散乱も落とす・塊の中は削らず境目だけ深く削る浸食) | Bliss Shaders (X0nk) の雲の見え方と考え方を参考に独自実装 (コードは不使用) | lib/sky/cloud_density.glsl, cloud_lighting.glsl |
| バニラの形の雲 (雲の形 バニラの形) | Nostalgia (RRe36) の雲の見え方を参考に独自実装 (コードは不使用) | lib/sky/cloud_vanilla.glsl |
| 雨の水たまりの模様 | Nostalgia (RRe36) の水たまりの見え方と規模を比較の基準にした (コードは不使用) | `lib/surface/puddle.glsl` |
| 空中遠近 (消散と内散乱を組にし、遠景を地平線の空へ収束させる) | Koschmieder, "Theorie der horizontalen Sichtweite", Beiträge zur Physik der freien Atmosphäre, 1924 | lib/sky/fog.glsl |
| 高さフォグの閉形式の光学的深さ | Quilez, "fog" (iquilezles.org) の指数の積分の考え方。上端のロジスティックの積分は独自に導出 | lib/sky/fog.glsl |
| 遠方区間と画面空間の光芒 | Mitchell, "Volumetric Light Scattering as a Post-Process", GPU Gems 3, 2007 | lib/sky/volumetrics.glsl, lib/sky/godrays.glsl |
| 時間帯・天気・バイオームで切り替えるフォグの構成と、太陽側で強く光る霧 (Bliss 風のスタイル) | Bliss Shaders (X0nk) の見え方と考え方を参考に独自実装 (コードは不使用) | lib/sky/fog.glsl, fog_styles.glsl |
| 2 成分のもやと朝の霧の構成 (Nostalgia 風のスタイル) | Nostalgia Shader (RRe36) の見え方と考え方を参考に独自実装 (コードは不使用) | lib/sky/fog_styles.glsl |
| 地表の霧の塊と浸食 (2D の被覆で塊を作り 3D ノイズの閾値を被覆で動かす)、霧の自己遮蔽、手前を抜く立ち上げ | Schneider, "The Real-time Volumetric Cloudscapes of Horizon Zero Dawn", SIGGRAPH 2015 / Bauer, "Creating the Atmospheric World of Red Dead Redemption 2", SIGGRAPH 2019 Advances / Epic Games, Unreal Engine の Volumetric Fog (Near Fade In Distance) の考え方。自己遮蔽の閉形式は独自に導出 | lib/sky/fog.glsl, lib/sky/volumetrics.glsl |
| 体積雲のレイマーチと天気マップ | Schneider, "The Real-time Volumetric Cloudscapes of Horizon Zero Dawn", SIGGRAPH 2015 | lib/sky/cloud_weather.glsl, cloud_march.glsl, program/sky/cloud_weather.csh, cloud_march.fsh, cloud_upscale.fsh |
| 大気の高さ分布 | Kasten & Young, "Revised optical air mass tables and approximation formula", Applied Optics 1989 | lib/sky/atmosphere.glsl |
| 月面の反射 | Lommel-Seeliger の法則 | lib/sky/celestial.glsl |
| GGX / 可視法線サンプリング | Heitz, "Understanding the Masking-Shadowing Function", JCGT 2014 / "Sampling the GGX Distribution of Visible Normals", JCGT 2018 | lib/surface/brdf.glsl, reflection.glsl |
| 球冠 VNDF サンプリング | Dupuy & Benyoub, "Sampling Visible GGX Normals with Spherical Caps", HPG 2023 | lib/surface/reflection.glsl |
| マルチスキャッタ GGX | Kulla & Conty, "Revisiting Physically Based Shading at Imageworks", SIGGRAPH 2017 / Fdez-Agüera, "A Multiple-Scattering Microfacet Model for Real-Time Image-based Lighting", JCGT 2019 | lib/surface/brdf.glsl |
| 拡散モデル (EON) | Portsmouth et al., "EON: A practical energy-preserving rough diffuse BRDF", JCGT 2025 | lib/surface/brdf.glsl |
| GTAO | Jimenez et al., "Practical Real-Time Strategies for Accurate Indirect Occlusion", SIGGRAPH 2016 | program/surface/gi_raw.csh |
| 反射率の測定値・濡れた面 | Lagarde, "Water drop 2b - Dynamic rain and its effects", 2013 | program/surface/gbuffers_solid.fsh |
| 濡れた地面の吸水の暗さと水膜の艶を別に描く (粒の隙間が水で満ちて暗くなり、表面の薄い膜だけが鏡に近づく)、雨を遮る屋根を雨専用の高さで判定する | Lagarde, "Water drop 3b - Physically based wet surfaces", 2013 / Lekner & Dorf, "Why some things are darker when wet", Applied Optics 1988 / Lagarde, "Water drop 2b" が紹介する雨用の深度による遮りの考え方を参考に独自実装 (高さは影パスの地形の上面から列ごとに集める) | lib/surface/rain_wet.glsl、lib/buffers/rain_roof.glsl |
| 水たまりの雨の波紋 (着水ごとの輪の速さ・寿命・届く距離。毛管重力波の群速度と減衰で目安を決めた) | Denner et al., "Dispersion and viscous attenuation of capillary waves with finite amplitude", 2017 / Lagarde, "Water drop 2b" の波紋のアニメーションの考え方を参考に独自実装 | lib/surface/puddle_ripples.glsl |
| 雨粒の輪の帯 (最小群速度で広がる静かな円の外に並ぶ波、波長 3 cm 前後、1 点の揺れ毎秒約 5 回) | Le Méhauté, "Gravity-capillary rings generated by water drops", JFM 1988 / Craeye et al., "Ring-waves generated by water drops impacting on water surfaces at rest", IEEE JOE 1999 / Bliven et al., "Characterization of ring wave spectra for natural rain", 1998 / Zhu et al., "Experiments on ring wave packet generated by water drop", Chinese Science Bulletin 2008 | lib/surface/puddle_ripples.glsl |
| 雨に打たれた雪の反射率と見え方 | Warren, "Optical properties of snow", Rev. Geophys. 1982 / Malinka et al., "Metamorphism of snow on Arctic sea ice during the melt season", The Cryosphere 2022 | lib/surface/rain_wet.glsl |
| RSM | Dachsbacher & Stamminger, "Reflective Shadow Maps", I3D 2005 | program/surface/gi_raw.csh |
| 雨筋の見え方 (水滴の屈折の前方散乱、光源ごとの照らし方、筋の透け、落下軸に近い角度での短縮) | Garg & Nayar, "Photorealistic Rendering of Rain Streaks", SIGGRAPH 2006 / Garg & Nayar, "Vision and Rain", IJCV 2007 | lib/sky/precipitation_light.glsl, precipitation_particles.glsl |
| 天頂・足元で雨の板が見えないように被覆を落とす | Wang & Wade, "Rendering Falling Rain and Snow", SIGGRAPH 2004 | lib/sky/precipitation_particles.glsl |
| 雨の跳ね・逆光で光る雨・稲妻の間の雨の透け | Tatarchuk, "Artist-Directable Real-Time Rain Rendering in City Environments", SIGGRAPH 2006 Course / Lagarde, "Water drop 2a - Dynamic rain and its effects", 2012 | program/sky/rain_splash.csh, weather.fsh |
| 灯りに浮かぶ雨の仮想奥行き層 | Lagarde, "Water drop 2a - Dynamic rain and its effects", 2012 | lib/sky/rain_far.glsl |
| 平面の反射体を鏡映した虚像の光源 (鏡面で反射した光源を探すために、実在しない仮想の光源へ影のレイを向ける) | Ward, "The RADIANCE Lighting Simulation and Rendering System", SIGGRAPH 1994 の virtual sources | lib/surface/reflector_light.glsl |
| 反射体の面の縁を粗さの広がり (経路長 x ローブの半幅) でぼかす | 平面の仮想光源を面光源として扱う考え方 (Real-time indirect illumination by virtual planar area lights, Computers & Graphics 2021 を参考に独自実装) | lib/surface/reflector_light.glsl |
| 金属・鉱物ブロックのキラキラ (法線分布の確率を、ワールドに固定した 1/16 ブロックのセルごとの微小面に置き換える) | Yan et al., "Rendering Glints on High-Resolution Normal-Mapped Specular Surfaces", ACM TOG 2014 / Zirr & Kaplanyan, "Real-time Rendering of Procedural Multiscale Materials", I3D 2016 の考え方を参考に独自実装 | lib/surface/reflector_glint.glsl |
| 鉱物・金属ブロックの反射光の模様 (凹凸のある面が反射の向きをずらし、受ける点の光の密度が写像のヤコビアンの逆数になる。1 次近似でテクスチャの明るさのラプラシアンから求め、反射のぼけをミップの段で受ける) | Mitchell & Hanrahan, "Illumination from Curved Reflectors", SIGGRAPH 1992 の考え方を参考に独自実装 | lib/surface/reflector_light.glsl、tools/gen_reflector_maps.py |
| 金属・鉱物・ガラス・氷・水のコースティクス (光源側から光子を反射・屈折させ、受ける面に平行四辺形の足跡を積む。足跡は隣の光子との着地点の差で決め、大きい足跡は粗い段へ) | 光子を光源から追って集光の模様を積む photon map の caustic map (Jensen, "Global Illumination using Photon Maps", EGWR 1996) と、隣の光線との差で足跡を決める ray differentials (Igehy, "Tracing Ray Differentials", SIGGRAPH 1999) の考え方を参考に独自実装 | `program/surface/reflector_caustic.csh`、`program/surface/glass_caustic.csh`、`program/surface/water_reflect.csh`、`program/surface/puddle_reflect.csh`、`lib/surface/reflector_caustic.glsl`、`lib/surface/caustic_{deposit,footprint,lod,photons}.glsl`、`lib/surface/glass_caustic*.glsl`、`tools/gen_reflector_maps.py` |
| ガラスの入口・出口での屈折と、厚みによる透過色 | スネルの法則、誘電体のフレネル方程式、ベール・ランベルトの法則 | `lib/surface/glass_refraction.glsl`、`lib/surface/glass_trace.glsl`、`lib/surface/glass_optics.glsl` |
| 水底のコースティクスのぼけ (太陽の見かけの大きさと水の散乱で、深い所の細い網目や分散の縁をならす) | [Guardado と Sánchez-Crespo, *Rendering Water Caustics*](https://developer.nvidia.com/gpugems/gpugems/part-i-natural-effects/chapter-2-rendering-water-caustics) の太陽の視直径と、[Hieronymi と Macke, *On the influence of wind and waves on underwater irradiance fluctuations*](https://doi.org/10.5194/os-8-455-2012) の水中の照度変動を参考に、円盤の投影をガウスで近似 | `lib/common/water_normal.glsl` |
| 粗い誘電体の透過 | Walter et al., "Microfacet Models for Refraction through Rough Surfaces", EGSR 2007 | lib/surface/water_shading.glsl, program/surface/translucent_composite.fsh |
| 純水の吸収係数 | Pope & Fry, "Absorption spectrum (380-700 nm) of pure water", Applied Optics 1997 | lib/common/water_waves.glsl |
| POM | Tatarchuk, "Dynamic Parallax Occlusion Mapping with Approximate Soft Shadows", I3D 2006 | program/surface/gbuffers_solid.fsh |
| AgX トーンマップ | Troy Sobotka の AgX (Blender 4.0 の実装と公開されている多項式近似) | lib/post/tonemap.glsl |
| 局所トーンマップの局所の明るさ (画素自身をガイドにしたガイデッドフィルタ) | He, Sun, Tang, "Guided Image Filtering", ECCV 2010 | lib/post/local_tonemap.glsl, program/post/bloom_down.fsh, bloom_blur.fsh |
| ビーコンの光線の散乱の積分 (ガウスの円柱を視線で積分する erf の近似) | S. Winitzki, "A handy approximation for the error function and its inverse", 2008 | lib/sky/beacon_beam.glsl |
| ACES fit | Stephen Hill, "ACES Filmic Tone Mapping Curve" (BakingLab, MIT) の近似式 | lib/post/tonemap.glsl |
| PBR Neutral トーンマップ | Khronos Group, "Khronos PBR Neutral Tone Mapper" 仕様 | lib/post/tonemap.glsl |
| ブルームの縮小フィルタ | Jimenez, "Next Generation Post Processing in Call of Duty: Advanced Warfare", SIGGRAPH 2014 | program/post/bloom_down.fsh |
| Karis average / TAA | Karis, "High Quality Temporal Supersampling", SIGGRAPH 2014 | program/post/taa.fsh, bloom_down.fsh, program/surface/reflection_trace.csh, reflection_filter.csh |
| 粗い反射の空間のぼかしの法線の重み (ローブの半角 90 m/(1+m) 度) | Zhdan, "Fast Denoising with Self-Stabilizing Recurrent Blurs" (ReBLUR), NVIDIA GTC 2020 | program/surface/reflection_filter.csh |
| 法線の傾きを粗さに足す (法線のばらつきから粗さを広げる) | Toksvig, "Mipmapping Normal Maps", Journal of Graphics Tools 2005 | program/surface/gbuffers_solid.fsh |
| TAA の variance clipping | Salvi, "An Excursion in Temporal Supersampling", GDC 2016 / Pedersen, "Temporal Reprojection Anti-Aliasing in INSIDE", GDC 2016 | program/post/taa.fsh |
| モーションブラー | McGuire et al., "A Reconstruction Filter for Plausible Motion Blur", I3D 2012 | program/post/motion_blur.fsh |
| 被写界深度の前ボケ (タイルごとの最大半径と被覆率による合成) | [AMD FidelityFX Depth of Field 1.1](https://gpuopen.com/manuals/fidelityfx_sdk/techniques/depth-of-field/) のタイルの拡張と前景の合成を参考に自前実装 | program/post/dof_tiles.csh, dof_near.csh, dof.fsh |
| 前ボケに隠れた背景 | [ハイブリッド被写界深度の研究](https://arxiv.org/abs/2210.04981) の部分遮蔽をレイで補う考え方を参考に、既存のボクセルと地形の面の記録で自前実装 | program/post/dof_background.csh, dof.fsh |
| 大きな前ボケの被覆率と背後の補間 | [Jimenez, Next Generation Post Processing (2014)](https://www.iryoku.com/next-generation-post-processing-in-call-of-duty-advanced-warfare) の散乱の近似と [Abadie, A Life of a Bokeh (2018)](https://advances.realtimerendering.com/s2018/) の前景の穴埋めを参考に自前実装 | lib/post/dof.glsl, program/post/dof.fsh |
| CAS | AMD FidelityFX Contrast Adaptive Sharpening (アルゴリズムを参照して自前実装) | program/post/final.fsh |
| Purkinje 効果の桿体輝度 | Larson et al., "A Visibility Matching Tone Reproduction Operator for High Dynamic Range Scenes", TVCG 1997 | lib/post/grading.glsl |
| ASC CDL | American Society of Cinematographers, ASC Color Decision List | lib/post/tonemap.glsl, program/post/final.fsh |
| Oklab | Björn Ottosson, "A perceptual color space for image processing" (2020) | lib/post/color_grade.glsl |
| カラーグレーディングの段の分け方と順番 (オフセット・コントラストとピボット・HDR のゾーン・リフト / ガンマ / ゲイン) | Blackmagic Design, DaVinci Resolve Reference Manual の Color ページの説明 | lib/post/color_grade.glsl |
| フィルム風の LUT の特性 (コントラスト・彩度・色の傾向・色温度) | Kodak の技術資料 E-4050 (Portra 400)・Ektar 100 の製品説明・VISION3 500T 5219/7219 の技術資料、富士フイルムの Fujichrome Velvia 50 / Provia 100F のデータシート・Motion Picture Film Manual (Eterna) の文章の説明から値を決めた近似。メーカーの LUT や測定データは使っていない | tools/look_luts/*.json |
| ブリーチバイパス・クロスプロセスの見た目 | 現像の手法の一般的な説明 (Wikipedia の Bleach bypass / Cross processing の項) | lib/common/look_presets.glsl |
| 単調な 3 次補間 (トーンカーブ) | Fritsch & Carlson, "Monotone Piecewise Cubic Interpolation", SIAM J. Numer. Anal. 1980 / Fritsch & Butland 1984 | lib/post/color_grade.glsl |
| 水の法線の 3 次 B スプラインを双線形 4 回で引く | Sigg & Hadwiger, "Fast Third-Order Texture Filtering", GPU Gems 2, 2005 | lib/common/water_waves.glsl |
| 水面のきらめきの鏡面点の密度と曲率 | Longuet-Higgins, "Reflection and refraction at a random moving surface", J. Opt. Soc. Am. 1960 | lib/common/water_glitter.glsl |
| CCD の縦スミア (スミア比 = 転送時間 / 蓄積時間、蓄積時間に反比例する露出連動) | Stanford EE392B Lecture 3 (A. El Gamal) | lib/post/analog.glsl, program/post/analog_smear.csh |
| 上下に伸びる淡い白い縦スミアと暗い被写体の白点、素子の世代でスミアが違う向き | Sony SSC-CD47P 取扱説明書 (Typical CCD Phenomena)、Sony SSC-DC54AP データシート | lib/post/analog.glsl, analog_presets.glsl |
| CCD スミアを独立の効果にする発想 | BadCamera (rosarydigital) の発想のみ (コードは不使用) | lib/post/analog.glsl |
| DV の色差の間引き (4:1:1 / 4:2:0)・標本の位置と、形式の数値 | Adam Wilt, "DV FAQ (technical)"、AviSynth+ documentation の Sampling、Wikipedia の DV / HDV / Chroma subsampling の項 | lib/post/analog.glsl, analog_formats.glsl |
| Y'CbCr の係数と Rec.709 の OETF | ITU-R BT.601 / BT.709、Telestream, "A Guide to Standard and High-Definition Digital Video Measurements" | lib/post/analog.glsl |
| インターレースの櫛・フィールドの順とケル係数 | Wikipedia の Interlaced video / Kell factor の項、dvmp.co.uk, "Digital Video and Field Order" | lib/post/analog.glsl, analog_formats.glsl, post_constants.glsl |
| ビデオカメラの輪郭強調とコアリング、ニーの点 | The Broadcast Bridge, "Creating Video Looks Using Camcorder Image Adjustments"、Sony EXST_EN09 | lib/post/analog.glsl |
| ビデオのニーとホワイトクリップ 109 % | Sony のカメラ機能活用集 (KNEE)・CSTGB05-0 | lib/post/analog.glsl |
| センサーのノイズ (ショットノイズ・暗電流と読み出し・固定パターンノイズ・ホットピクセル)、色ノイズの暗部への偏り | Teledyne, "Dark Current" / "Camera Test Protocol"、Wikipedia の Fixed-pattern noise / Defective pixel の項、Kodak KAI-16050 データシート (縦縞の向き)、AV Artifact Atlas の Chrominance Noise | lib/post/analog.glsl |
| DV の 8x8 のブロック・モスキートノイズ・動いた所のブロック | Adam Wilt, "DV FAQ" / "DV Pix - Image Artifacts"、AV Artifact Atlas の Mosquito Noise | lib/post/analog.glsl |
| テープのドロップアウトの隠し方とブロックの散らばり | Bristol Theatre Collection, "Preserving video from MiniDV tapes"、dvinfo.net, "Consumer Digital Video Recording and Data Formats" | lib/post/analog.glsl |
| CCD のブルーミング (飽和容量を超えた電荷が隣の画素へあふれる) | Evident Scientific, "CCD Blooming"、Oxford Instruments, "CCD Blooming and Anti Blooming"、Adimec, "Blooming suppression and Smear rejection with CCD machine vision cameras" | lib/post/analog.glsl |
| 星の V 等級から大気の外の照度 (J_V = 2.54e-6 lx x 10^(-0.4 V)) | Crumey, "Human contrast threshold and astronomical visibility", MNRAS 442 (2014) §2.4 | lib/sky/celestial.glsl |
| B-V から星の有効温度 | Ballesteros, "New insights into black bodies", EPL 97 (2012) | tools/gen_star_catalog.py |
| CIE 1931 の等色関数の解析近似 | Wyman, Sloan, Shirley, "Simple Analytic Approximations to the CIE XYZ Color Matching Functions", JCGT 2(2) (2013) | tools/gen_star_catalog.py |
| 肉眼の星の色の大まかな分布 | Bright Star Catalogue と HYG の全天の統計を参考に、背景星 (3.5〜6.5 等) の色を生成 (個々のレコードは未使用)。背景星の数と銀緯の濃淡は下の Allen の星数、位置は天球に固定したハッシュで、実在の星ではない | tools/gen_star_catalog.py |
| 統計で置く暗い星 (6.5〜15.5 等) の等級と銀緯ごとの星の数 | Allen, "Astrophysical Quantities" 3rd ed. (1973) §117 Star Numbers の V の星数 (1 平方度あたりの m 等より明るい星の数、銀緯ごとの経度の平均) を、Ray が等級の帯ごとに log10 A = a + c (1 - abs(sin b)^0.8) へ当てはめた係数。星の位置と明るさは天球に固定したハッシュで置いたもので、実在の星ではない | tools/gen_star_catalog.py, lib/sky/celestial.glsl, textures/star_catalog.dat |
| エアマス | Kasten & Young, "Revised optical air mass tables and approximation formula", Applied Optics 28 (1989) | lib/sky/celestial.glsl |
| 夜空の大気光の明るさ・高さの形・色 (実在の星の表のある夜空) | 天頂の明るさ: Masana et al., "A multi-band map of the natural night sky brightness including Gaia and Hipparcos integrated starlight", MNRAS 501 (2021) 表 4。高さの形 (van Rhijn の式、発光層 87 km): 同 式 19、Leinert et al., "The 1997 reference of diffuse night sky brightness", A&AS 127 (1998)。輝線と擬連続光の天頂の強さ: Leinert et al. (1998) 表 13 | lib/sky/celestial.glsl |
| 黄道光の明るさ (実在の星の表のある夜空) | Leinert et al. (1998) の黄道光の表を V 等/平方秒角にした STScI, "Zodiacal Light contribution for the UV ETC background", TIR-CRDS-2015-01 (2015) 表 1 の値に、Ray が多項式を当てはめた | lib/sky/zodiacal_light.glsl |
| またたきの強さの天頂距離への依存 ((cos z)^(-11/6)) と対数正規の強度 | Osborn et al., "Atmospheric scintillation in astronomical photometry", MNRAS 452 (2015) §3 | lib/sky/celestial.glsl |
| 太陽の赤経の低精度の式 | U.S. Naval Observatory, "Approximate Solar Coordinates" | lib/sky/celestial.glsl |
| 銀河座標の北極と中心の向き | IAU SOFA / ERFA の icrs2g | lib/sky/celestial.glsl |
| 惑星の見かけの等級 (位相の多項式、土星の環を含む式と本体だけの式、天王星の緯度の項) | Mallama & Hilton, "Computing Apparent Planetary Magnitudes for The Astronomical Almanac", Astronomy and Computing 25 (2018) | lib/sky/planet_ephemeris.glsl |
| 惑星の色 (Johnson B・V と Cousins Rc の等級から帯域ごとの反射率の比) | Mallama, Krobusek & Pavlov, "Comprehensive wide-band magnitudes and albedos for the planets", Icarus 282 (2017) Table 3 の Reference。太陽の色は Ramírez et al., "The UBV(RI)C Colors of the Sun", ApJ 752 (2012) | tools/gen_planet_ephemeris.py |
| 木星・土星・天王星の自転軸と木星の System III の自転角 | Archinal et al., "Report of the IAU Working Group on Cartographic Coordinates and Rotational Elements: 2015", Celest. Mech. Dyn. Astr. 130 (2018) | lib/sky/planets.glsl, tools/gen_planet_ephemeris.py |
| 土星の環の範囲と光学的厚さの代表値 (Ray が滑らかにつないだ分布) | [NASA PDS Ring-Moon Systems Node, "Vital Statistics for Saturn's Rings"](https://pds-rings.seti.org/saturn/saturn_rings_table.html) | lib/sky/planets.glsl |
| 惑星の円盤の陰影 (Lambert と Lommel-Seeliger を混ぜる Lunar-Lambert 型と、その円盤での積分) | McEwen, "Photometric functions for photoclinometry and other applications", Icarus 92 (1991) | lib/sky/planets.glsl |
| 望遠鏡の中央遮蔽のある瞳の回折像 (振幅 2J1(x)/x - ε² 2J1(εx)/(εx)) と、支柱の回折の光条 | Born & Wolf, "Principles of Optics" 8.5.2 (円形の開口)、Schroeder, "Astronomical Optics" 2nd ed. (2000) の中央遮蔽と支柱の回折 | lib/post/telescope.glsl |
| ベッセル関数 J1 の多項式近似 | Abramowitz & Stegun, "Handbook of Mathematical Functions" 9.4.4・9.4.6 | lib/post/telescope.glsl |
| 望遠鏡の射出瞳と、目で見た時の点と面の明るさ (集光力と、射出瞳が目の瞳より小さい時の面の暗さ) | Clark, "Visual Astronomy of the Deep Sky" (1990) | lib/post/telescope.glsl |
| 銀河のバルジと円盤の明るさの輪郭 (一般化した Sérsic の輪郭 exp(-r^(1/n))、指数の円盤) と、その平面での積分 2πnΓ(2n) | Sérsic, "Influence of the atmospheric and instrumental dispersion on the brightness distribution in a galaxy", Boletín de la Asociación Argentina de Astronomía 6 (1963)、Freeman, "On the Disks of Spiral and S0 Galaxies", ApJ 160 (1970) | lib/sky/celestial.glsl, tools/gen_star_catalog.py |

## レンズの処方の出典

レンズプリセット 7-18 (lib/post/lens_presets.glsl, tools/gen_lens_ghosts.py) の処方は、次の特許の実施例の数値 (曲率半径・面間隔・屈折率・アッベ数) を公称焦点距離に拡大して使っています。有効半径は特許に無いため、surfaceandstop.com (https://surfaceandstop.com/lenses/) の推定値を使っています。13-18 は Bill Claff の PhotonsToPhotos Optical Bench (https://www.photonstophotos.net/GeneralTopics/Lenses/OpticalBench/OpticalBench.htm) の転記とも照合しています (Canon 50mm f/0.95 はこの転記だけです)。ゴーストの光路は Lee & Eisemann, "Practical Real-Time Lens-Flare Rendering", EGSR 2013 の近軸行列近似で解いています

| プリセット | 特許 |
|---|---|
| Zeiss Sonnar 50mm f/1.5 | US 2,186,621 (L. Bertele, 1940) Fig. 1 |
| Leica Summilux 35mm f/1.4 | US 2,975,673 (W. Mandler, E. Wagner, 1961) Table 1 |
| Canon 50mm f/1.2 | US 2,836,102 (H. Ito, 1958) Example 2 |
| Zeiss Hologon 15mm f/8 | US 3,661,447 (E. Glatzel, H. Schulz, 1972) Table I |
| Carl Zeiss Jena Flektogon 20mm f/4 | DE 1,192,845 B (VEB Carl Zeiss Jena, 1965) 実施例 1 |
| Minolta Fish-eye Rokkor 16mm f/2.8 | US 3,589,798 (T. Ogura, 1971) Embodiment II |
| Nikon Gyogyotto 20mm f/8 | US 5,949,588 (K. Ohshita, A. Shibayama, 1999) Table 8 |
| Voigtländer Ultra Wide-Heliar 12mm f/5.6 | JP 2001-124985 A (コシナ, 2001) 実施例 1 |
| Canon New FD 14mm f/2.8L | JP S57-64716 A (池森敬二, 1982) 実施例 1 |
| Minolta STF 135mm f/2.8 [T4.5] | JP H11-231209 A (工藤吉信, 1999) 実施例 1 |
| Pentax SMC FA 28mm f/2.8 Soft | US 5,822,132 (J. Hirakawa, 1998) Example 1 |
| Canon 50mm f/0.95 | JP S39-10178 (キヤノン, 1964) 実施例 1 (原本は未確認) |

## 天体データと素材

星と深天体の位置・等級・色指数・径・位置角、惑星の軌道要素などは、個々の数値を事実として採録した。天体ごとの出典は `tools/star_catalog.csv` と `tools/deep_sky.csv` に記載している。

| 用途 | 出典・ライセンス |
|---|---|
| 恒星の測光 (等級・B−V) と一部の位置 | [Wikidata](https://www.wikidata.org/) の個別項目。構造化データは [CC0 1.0](https://www.wikidata.org/wiki/Wikidata:Licensing)。 |
| 恒星 88 行の位置 | Munn, Subasavage, Harris & Tilleman (2022), [UBAD](https://doi.org/10.3847/1538-3881/ac41d2), Table 2 ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/))。単一元期の ICRS 観測を HIP 番号で照合して抜粋し、配布表では天球方向に変換。 |
| 明るい恒星 199 行と前景星 18 行 | SAO Staff (1966), [Smithsonian Astrophysical Observatory Star Catalog](https://heasarc.gsfc.nasa.gov/W3Browse/all/sao.html) ([NASA Open Data の米国政府著作物表示](https://data.nasa.gov/dataset/smithsonian-astrophysical-observatory-star-catalog))。J2000 の位置を ICRS に変換し、前景星は眼視等級も採録。199 行中 3 行は WDS の相対位置で配置。 |
| 恒星 12 行の位置 | Corbin & Urban (1991), U.S. Naval Observatory, [Astrographic Catalog of Reference Stars (ACRS)](https://heasarc.gsfc.nasa.gov/W3Browse/all/acrs.html)。Part 1 の J2000 の位置を ICRS に変換。 |
| トラペジウムの相対位置 | U.S. Naval Observatory, [Washington Double Star Catalog (WDS)](https://heasarc.gsfc.nasa.gov/W3Browse/all/wds.html) の STF 748。離角・位置角から θ1 Ori A・B・D の位置を算出。 |
| 恒星の固有名・同定、すばるの 3 星の位置・V 等級 | IAU Working Group on Star Names, [IAU Catalog of Star Names (IAU-CSN)](https://www.pas.rochester.edu/~emamajek/WGSN/IAU-CSN.txt) (2022-04-04 版、[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/))。名称・識別子を抜粋し、Celaeno・Asterope・Pleione の位置を配布表で天球方向に変換。 |
| 銀河の位置・測光・径・位置角 | de Vaucouleurs et al. (1991), [Third Reference Catalogue of Bright Galaxies (RC3)](https://heasarc.gsfc.nasa.gov/W3Browse/all/rc3.html)。 |
| 惑星状星雲の位置など | Acker et al. (1992), [Strasbourg-ESO Catalogue of Galactic Planetary Nebulae](https://heasarc.gsfc.nasa.gov/W3Browse/all/plnebulae.html)。 |
| M13 の位置・測光・大きさ | Harris (1996, 2010 版), [Catalog of Parameters for Milky Way Globular Clusters](https://physics.mcmaster.ca/~harris/mwgc.dat)。 |
| 星雲・星団の位置・等級・径 | Hirshfeld & Sinnott 編, [Sky Catalogue 2000.0, Vol. 2, Table III](https://heasarc.gsfc.nasa.gov/W3Browse/all/messier.html)。M42・M43 の位置は上記の SAO。 |
| 星座線・恒星と深天体の案内 | Ray が線の端点を選び、上記の恒星と深天体の位置・径から `shaders/textures/star_overlay.dat` を生成。 |
| 惑星の暦 (2026–2050 年) と木星の 4 衛星の平均軌道 | NASA/JPL Solar System Dynamics, [Horizons](https://ssd.jpl.nasa.gov/horizons/) (DE441・JUP365)。[JPL SSD の FAQ](https://ssd.jpl.nasa.gov/faq.html) は同サイトのデータをパブリックドメインと明記。計算位置から惑星の位置補正と衛星の円軌道を求め、係数を同梱。 |
| 惑星の近似軌道 | Standish & Williams (1992), [JPL Approximate Positions of the Planets](https://ssd.jpl.nasa.gov/planets/approx_pos.html)。Table 2a・2b の軌道要素・追加項を `tools/planet_elements.csv` に採録し、Horizons 由来の補正とともに `shaders/textures/planet_ephemeris.dat` に格納。 |
| 惑星・衛星の物理量 | NASA/JPL [Horizons](https://ssd.jpl.nasa.gov/horizons/) の天体情報と [JPL Planetary Satellite Physical Parameters](https://ssd.jpl.nasa.gov/sats/phys_par/)。半径・扁平率・衛星の V(1,0) を採録。 |
| 天の川の面光・星数・拡大用タイル | Ray が文献の数値と以下の塵の地図から視線積分で生成。文献ごとの出典は [`tools/milky_way/sources.csv`](tools/milky_way/sources.csv)。細かなフィラメントや発光域は合成し、15.5 等を超える背景星は星数を外挿して配置。 |
| 2 kpc までの天の川の塵 | Edenhofer, G. et al. (2024), [3D dust map v1.0.2 と補助地図](https://doi.org/10.5281/zenodo.10658339) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/))。主地図と補助地図の増分を Ray の視線に沿って積分し、視覚域の消散に変換して面光と星数に反映。 |
| 2〜2.8 kpc の天の川の塵 | Dharmawardena, T. E. et al. (2024), [All-sky 3D dust density and extinction maps](https://doi.org/10.5281/zenodo.11448780) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/))。消散の増分を Ray の格子に取り直して 1 度で平滑化し、手前の地図につないだ。 |
| 天の川の暗所視 | [Govardovskii et al. (2000)](https://doi.org/10.1017/S0952523800174036) の A1 視物質の α 帯 (λmax = 507 nm) に、[van de Kraats & van Norren (2007)](https://doi.org/10.1364/JOSAA.24.001842) に基づく眼球媒質の透過率 (20 歳、[CIE 203:2012 正誤表](https://files.cie.co.at/Pubs/Corrigenda/Err1_to_cie203_2012.pdf) の式 4) を掛け、ピークを 1 に正規化。 |
| M42・M31・M45 の拡大用タイル | Ray が深天体の数値と模型から、写真を使わず `shaders/textures/deep_sky_detail_*.dat` を生成。[Hubble Orion Treasury](https://esahubble.org/images/heic0601a/) と [Panchromatic Hubble Andromeda Treasury](https://esahubble.org/images/heic1502a/) は輪郭・構造の比較にのみ参照。 |
| 月の満ち欠けのアトラス | NASA SVS, [Moon Phase and Libration, 2023 South Up](https://svs.gsfc.nasa.gov/5049) (パブリックドメイン)。制作: USRA/Ernie Wright、USRA/David Ladd、NASA/GSFC/Noah Petro。動画から 8 段階のフレームを採り、軸と大きさをそろえた (`shaders/textures/moon_phases.png`)。 |

**CC BY 4.0 の通知:** 以下のファイルに含まれる出典由来の部分には、上記の [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) が適用される。このライセンスで認められる利用に、Ray Shader License の追加の制限はかからない。

- UBAD・IAU-CSN: `tools/star_catalog.csv`、`tools/star_overlay_lines.csv`、`shaders/textures/star_catalog.dat`、`shaders/textures/star_overlay.dat`
- Edenhofer・Dharmawardena: `shaders/textures/milky_way.dat`、`shaders/textures/milky_way_stars.dat`、`shaders/textures/milky_way_detail_1.dat`、`shaders/textures/milky_way_detail_2.dat`、`shaders/textures/milky_way_detail_3.dat`、`tools/milky_way/table.json` と `shaders/lib/sky/milky_way.glsl` (表に対応する定数)

## 素材

| 素材 | 出典・ライセンス | 使用箇所 |
|---|---|---|
| 絞りの回折の光条 | Ray が絞り形状をもとに計算したテクスチャ。回折の手順は Hullin et al., "Physically-Based Real-Time Lens Flare Rendering", ACM TOG 2011、等色関数の近似は Wyman, Sloan & Shirley, "Simple Analytic Approximations to the CIE XYZ Color Matching Functions", JCGT 2013 | tools/gen_lens_textures.py, textures/lens_starburst.dat |

## 参考にしたシェーダー (コード不使用)
すべて大変大好きなシェーダーです！  
尊敬しています

Rethinking Voxels (gri573), Shrimple (Null-MC), Photon (sixthsurge), iterationT (Tahnass), Nostalgia / Kappa (RRe36), Chocapic13, Bliss (X0nk), BSL (capt tatsu), Complementary (EminGT), Solas / Revelation (HaringPro) 等

## ツール

- glslang (Khronos Group) - 検証に使用 (同梱しない)
- [Iris](https://github.com/IrisShaders/Iris) と glsl-transformer - `tools/lib/IrisPrint.java` は glsl-transformer で再印字し、Iris の `CompatibilityTransformer` (LGPL-3.0) と同じ式で未使用関数の削除条件を再現する
