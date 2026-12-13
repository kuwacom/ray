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
| 天の川の表: Ray が文献の値と 3D の塵の地図から計算した表 | 銀河の 3D の模型を太陽から視線積分した。星の密度: Jurić et al., ApJ 673, 864 (2008) の薄い円盤・厚い円盤、Reid et al., ApJ 885, 131 (2019) の腕の対数螺旋と太陽の位置、Wegg, Gerhard & Portail, MNRAS 450, 4050 (2015) の棒、Dwek et al., ApJ 445, 716 (1995) のバルジの形、Bland-Hawthorn & Gerhard, ARA&A 54, 529 (2016) の質量。光度関数: Bahcall & Soneira, ApJS 44, 73 (1980)、正規化は上の Allen の星数。塵の円盤・腕・反り: Drimmel & Spergel, ApJ 556, 181 (2001)、赤化: Cardelli, Clayton & Mathis, ApJ 345, 245 (1989) と内側の R_V: Nataf et al., ApJ 769, 88 (2013)、揺らぎ: Kainulainen et al. (2009)、Miville-Deschênes et al. (2010)。遠くの分子雲の塊: Miville-Deschênes, Murray & Lee, ApJ 834, 57 (2017) の雲の統計、Bohlin, Savage & Drake, ApJ 224, 132 (1978) のガスと塵の比。輝線: Kennicutt, ARA&A 36, 189 (1998)、Hill et al., ApJ 686, 363 (2008) の WIM の規格化、Haffner et al., Rev. Mod. Phys. 81, 969 (2009)。暗所視: CIE 1951 の V'(λ)。値ごとの出典は tools/milky_way/sources.csv | tools/gen_milky_way.py, tools/milky_way/, lib/sky/milky_way.glsl, textures/milky_way.dat, textures/milky_way_stars.dat |
| 1.25 kpc 以内の塵 (3D の消散の地図) | Edenhofer, G. et al., "A parsec-scale Galactic 3D dust map out to 1.25 kpc from the Sun", A&A 685, A82 (2024)、データ v1.0.2 (Zenodo, [doi:10.5281/zenodo.10658339](https://doi.org/10.5281/zenodo.10658339))、[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。1.25〜2 kpc は同じ記録の補助の地図 (validation_with_less_data_but_2kpc_mean_and_std_healpix.fits) の増分。変更: 事後平均の密度を Ray の表の向きと距離の格子に積分して A_V (論文の係数 2.8) にし、より遠くは塵の円盤の模型につないで、天の川の表の τ と面光・星の数に畳んだ。地図そのものは配布しない | tools/gen_milky_way.py |
| 2〜2.8 kpc の塵 (3D の消散の地図) | Dharmawardena, T. E. et al., "All-sky three-dimensional dust density and extinction Maps of the Milky Way out to 2.8 kpc", MNRAS 532, 3480 (2024)、データ (Zenodo, [doi:10.5281/zenodo.11448780](https://doi.org/10.5281/zenodo.11448780))、[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。変更: 累積の消散の中央値 (Ext_Median_lbd) の約 2 kpc から 2.8 kpc までの増分を、Ray の表の向きと距離の格子に取り直して 1 度でならし、上の地図の先につないで天の川の表に畳んだ。地図そのものは配布しない | tools/gen_milky_way.py |
| 統計で置く暗い星 (6.5〜15.5 等) の等級と銀緯ごとの星の数 | Allen, "Astrophysical Quantities" 3rd ed. (1973) §117 Star Numbers の V の星数 (1 平方度あたりの m 等より明るい星の数、銀緯ごとの経度の平均) を、Ray が等級の帯ごとに log10 A = a + c (1 - abs(sin b)^0.8) へ当てはめた係数。星の位置と明るさは天球に固定したハッシュで置いたもので、実在の星ではない | tools/gen_star_catalog.py, lib/sky/celestial.glsl, textures/star_catalog.dat |
| エアマス | Kasten & Young, "Revised optical air mass tables and approximation formula", Applied Optics 28 (1989) | lib/sky/celestial.glsl |
| 夜空の大気光の明るさ・高さの形・色 (実在の星の表のある夜空) | 天頂の明るさ: Masana et al., "A multi-band map of the natural night sky brightness including Gaia and Hipparcos integrated starlight", MNRAS 501 (2021) 表 4。高さの形 (van Rhijn の式、発光層 87 km): 同 式 19、Leinert et al., "The 1997 reference of diffuse night sky brightness", A&AS 127 (1998)。輝線と擬連続光の天頂の強さ: Leinert et al. (1998) 表 13 | lib/sky/celestial.glsl |
| 黄道光の明るさ (実在の星の表のある夜空) | Leinert et al. (1998) の黄道光の表を V 等/平方秒角にした STScI, "Zodiacal Light contribution for the UV ETC background", TIR-CRDS-2015-01 (2015) 表 1 の値に、Ray が多項式を当てはめた | lib/sky/zodiacal_light.glsl |
| またたきの強さの天頂距離への依存 ((cos z)^(-11/6)) と対数正規の強度 | Osborn et al., "Atmospheric scintillation in astronomical photometry", MNRAS 452 (2015) §3 | lib/sky/celestial.glsl |
| 太陽の赤経の低精度の式 | U.S. Naval Observatory, "Approximate Solar Coordinates" | lib/sky/celestial.glsl |
| 銀河座標の北極と中心の向き | IAU SOFA / ERFA の icrs2g | lib/sky/celestial.glsl |
| 暗所視の視感効率 | CIE, [Spectral luminous efficiency for scotopic vision](https://doi.org/10.25039/CIE.DS.gr6w4b5g), CIE 018:2019 Table 2 ([CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/))。380–720 nm を 10 nm 間隔で抜粋し、天の川の暗所視の近似係数を計算 | tools/gen_milky_way.py |
| すばるの Celaeno・Asterope・Pleione | IAU WGSN, [IAU Catalog of Star Names](https://www.pas.rochester.edu/~emamajek/WGSN/IAU-CSN.txt) (2022-04-04 版、CC BY) の位置と V 等級 | tools/star_catalog.csv, textures/star_catalog.dat |
| 惑星の近似の位置 (ケプラー要素と Table 2b の追加項による日心位置の手順) | Standish & Williams (1992), "Orbital Ephemerides of the Sun, Moon, and Planets"、[JPL "Approximate Positions of the Planets"](https://ssd.jpl.nasa.gov/planets/approx_pos.html) | tools/gen_planet_ephemeris.py, lib/sky/planet_ephemeris.glsl |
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

## 素材

| 素材 | 出典・ライセンス | 使用箇所 |
|---|---|---|
| 満ち欠けごとの月の画像 (8 段、写真は NASA の Lunar Reconnaissance Orbiter (LRO) の画像と高度計のデータから作られたもの) | NASA's Scientific Visualization Studio, "Moon Phase and Libration, 2023 South Up" (SVS 5049, https://svs.gsfc.nasa.gov/5049) の動画のフレーム。制作: USRA/Ernie Wright、USRA/David Ladd、NASA/GSFC/Noah Petro。パブリックドメイン (NASA の素材は著作権で保護されない)。月の自転軸の向きと大きさをそろえて 1 枚のアトラスにした | textures/moon_phases.png |
| 実在の明るい星の試作表 (約 300 星の位置・等級・B-V) | Ray が星を選び直し、Wikidata (構造化データは CC0 1.0、https://www.wikidata.org/wiki/Wikidata:Licensing) の各項目から試作の位置と測光を採った (項目の ID は tools/star_catalog.csv)。星の同定には IAU WGSN, "IAU Catalog of Star Names" (2022-04-04 版、https://www.pas.rochester.edu/~emamajek/WGSN/IAU-CSN.txt、CC BY) の名称・Bayer 記号・HIP 番号を使用。Wikidata の個別値には Hipparcos 再解析、Gaia、Tycho を原出典とするものがある。試作表の配布可否は、残る値を独立した測定値へ差し替え、出典を確認してから判断する | tools/star_catalog.csv, textures/star_catalog.dat |
| 明るい星 88 星の位置 | Munn, Subasavage, Harris, Tilleman (2022), "Accurate Ground-based Astrometry of Naked-eye Stars: The United States Naval Observatory Bright-star Astrometric Database", [AJ 163, 131](https://doi.org/10.3847/1538-3881/ac41d2)、[CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)。Table 2 の単一元期の ICRS 観測を HIP 番号で照合して採録。位置の元期は `astrometry` 欄に記載。Hipparcos と併合したカタログの位置・固有運動は使用していない | tools/star_catalog.csv, textures/star_catalog.dat |
| 明るい星 12 星の位置 | Corbin, Urban (1991), ["Astrographic Catalog of Reference Stars"](https://heasarc.gsfc.nasa.gov/W3Browse/all/acrs.html)、U.S. Naval Observatory。配布条件は [NASA Open Data の政府著作物](https://data.nasa.gov/dataset/astrographic-catalog-of-reference-stars)。測定履歴の確かな Part 1 の地上観測に基づく位置 (J2000) を、DM 番号または SAO の HD 番号で照合して ICRS に変換した。カタログの写真等級は使用していない | tools/star_catalog.csv, textures/star_catalog.dat |
| 明るい星 194 星の位置 | SAO Staff (1966), ["Smithsonian Astrophysical Observatory Star Catalog"](https://heasarc.gsfc.nasa.gov/W3Browse/all/sao.html)、J2000 位置は U.S. Naval Observatory の Clayton A. Smith による。配布条件は [NASA Open Data の政府著作物](https://data.nasa.gov/dataset/smithsonian-astrophysical-observatory-star-catalog)。SAO 番号と HD 番号で同定し、地上観測に基づく J2000 位置を ICRS に変換した。測光は使用していない | tools/star_catalog.csv, textures/star_catalog.dat |
| 惑星の暦の補正 (2026-2050 年) と木星の 4 衛星の平均の軌道 | NASA/JPL Solar System Dynamics, [Horizons System](https://ssd.jpl.nasa.gov/horizons/) (DE441 と JUP365 による計算値)。[NASA Open Data の Horizons](https://data.nasa.gov/dataset/horizons) は公開 (accessLevel public) で、ライセンスの指定はない。計算された位置を 6 時間 (衛星は 12 時間) おきに取得し、Ray が近似の位置との差を区間ごとの多項式に、衛星を円軌道に当てはめた係数だけを同梱する (取得した表そのものは同梱しない) | tools/gen_planet_ephemeris.py, textures/planet_ephemeris.dat |
| 惑星の半径・扁平率、衛星の半径と V(1,0) | Horizons の天体情報と [JPL の衛星の物理値](https://ssd.jpl.nasa.gov/sats/phys_par/) | tools/gen_planet_ephemeris.py, lib/sky/planets.glsl |
| 代表の深天体の中心・積分の等級・径・位置角 | 各カタログを [NASA HEASARC](https://heasarc.gsfc.nasa.gov/) の表で引き、天体ごとの値 (事実) だけを採録した (天体の出典は tools/deep_sky.csv)。銀河 (M31・M32・M110・大小マゼラン雲): de Vaucouleurs et al. (1991), Third Reference Catalogue of Bright Galaxies (rc3 表、BT と (B-V)T、D25・R25・位置角)。惑星状星雲 (M57・M27) の位置と径: Acker et al. (1992), Strasbourg-ESO Catalogue of Galactic Planetary Nebulae (plnebulae 表)。M13: Harris (1996, 2010 版), Catalog of Parameters for Milky Way Globular Clusters (globclust 表、位置・V・B-V・核半径・半光度半径・中心の面輝度)。M42・M43・M45・M1 の積分の V と径、M45・M1 の中心: Sky Catalogue 2000.0 Vol. 2 Table III (Hirshfeld, Sinnott 編、messier 表)。星雲の形・色と細部は Ray が観測写真と見比べて置いた模型で、測定値ではない | tools/deep_sky.csv, tools/gen_star_catalog.py, textures/star_catalog.dat |
| トラペジウム (θ1 Ori A・B・C・D) と NU Ori の位置・等級 | θ1 Ori C と NU Ori の位置は SAO (上の行と同じ NASA Open Data の政府著作物)。A・B・D は C からの離角と位置角 (U.S. Naval Observatory, [Washington Double Star Catalog](https://heasarc.gsfc.nasa.gov/W3Browse/all/wds.html) の STF 748 の最新の測定) で置いた。V と B-V は Wikidata (CC0) の各項目の Johnson V・B (Ducati 2002 の測光) | tools/star_catalog.csv, textures/star_catalog.dat |
| M42 の面光 | [M42 (Great Orion Nebula)](https://www.flickr.com/photo.gne?id=55358038885) by Brandon Ghany / Horizon Productions SFL ([CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)、[原画](https://commons.wikimedia.org/wiki/File:M42_(Great_Orion_Nebula)_%E2%80%93_2020-12-19_(55358038885).png))、[ESA/Hubble heic0601a](https://esahubble.org/images/heic0601a/): NASA, ESA, M. Robberto (Space Telescope Science Institute/ESA) and the Hubble Space Telescope Orion Treasury Project Team ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/))。両写真を再投影して合成し、点光源の抑制・色と積分光量の調整・縮小・対数符号化を行った | tools/gen_deep_sky_detail.py, textures/deep_sky_detail_*.dat |
| M31 の面光 | [M31 Andromeda galaxy (v2)](https://www.flickr.com/photos/kees-scherer/19971655225/) by Kees Scherer ([CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)、[原画](https://commons.wikimedia.org/wiki/File:M31_-_Andromeda_Galaxy_by_Kees_Scherer.jpg))、[ESA/Hubble heic2501a](https://esahubble.org/images/heic2501a/): NASA, ESA, B. Williams (University of Washington) ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/))。両写真を銀河の長軸に合わせて再投影・合成し、星の抑制・背景と色と積分光量の調整・縮小・対数符号化を行った | textures/deep_sky_detail_*.dat |
| M45・IC 349 の面光 | [The Pleiades Star Cluster](https://www.flickr.com/photos/srahn/48824393137/) by Stephen Rahn ([CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/)、[原画](https://commons.wikimedia.org/wiki/File:The_Pleiades_Star_Cluster_(48824393137).jpg))、[ESA/Hubble opo0036a](https://esahubble.org/images/opo0036a/): NASA/ESA and The Hubble Heritage Team (STScI/AURA), George Herbig and Theodore Simon (University of Hawaii). ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)、[ESA/Hubble の利用条件](https://esahubble.org/copyright/))。両写真を再投影し、星の抑制・反射光の抽出と着色・IC 349 の合成・積分光量の調整・縮小・対数符号化を行った | textures/deep_sky_detail_*.dat |
| 肉眼風の天の川 | [The Milky Way panorama (eso0932a)](https://www.eso.org/public/images/eso0932a/), ESO/S. Brunier ([CC BY 4.0](https://creativecommons.org/licenses/by/4.0/)、[公開 18 Mpx 版](https://cdn.eso.org/images/large/eso0932a.jpg))。銀河面付近を再投影し、輝星の抑制・縮小・色と明るさの調整を行った。分離しかけた星の点像は Ray の合成 | tools/gen_milky_way_detail.py, textures/milky_way_detail_*.dat |
| 15.5 等を超える拡大時の背景星 | 天の川の既存の星数の表 (上記の塵の地図と Allen・Bahcall–Soneira の文献値) の最も暗い帯から、等級とともに減る平均光量を保つ範囲で Ray が外挿。星の位置と色は天球に固定した合成 | lib/sky/faint_star_zoom.glsl |
| 星座線、恒星と深天体の案内 | 星座線は Ray が星の表から端点を選んで作成。恒星の位置と深天体の位置・径は上記の出典の値を使用 | tools/star_overlay_lines.csv, tools/gen_star_overlay.py, textures/star_overlay.dat |
| 絞りの回折の光条 | Ray が絞り形状をもとに計算したテクスチャ。回折の手順は Hullin et al., "Physically-Based Real-Time Lens Flare Rendering", ACM TOG 2011、等色関数の近似は Wyman, Sloan & Shirley, "Simple Analytic Approximations to the CIE XYZ Color Matching Functions", JCGT 2013 | tools/gen_lens_textures.py, textures/lens_starburst.dat |

## 参考にしたシェーダー (コード不使用)
すべて大変大好きなシェーダーです！  
尊敬しています

Rethinking Voxels (gri573), Shrimple (Null-MC), Photon (sixthsurge), iterationT (Tahnass), Nostalgia / Kappa (RRe36), Chocapic13, Bliss (X0nk), BSL (capt tatsu), Complementary (EminGT), Solas / Revelation (HaringPro) 等

## ツール

- glslang (Khronos Group) - 検証に使用 (同梱しない)
- [Iris](https://github.com/IrisShaders/Iris) と glsl-transformer - `tools/lib/IrisPrint.java` は glsl-transformer で再印字し、Iris の `CompatibilityTransformer` (LGPL-3.0) と同じ式で未使用関数の削除条件を再現する
