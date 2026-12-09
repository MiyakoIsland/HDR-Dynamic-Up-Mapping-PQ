/*
    HDR Dynamic Up-Mapping (PQ)
    Copyright (C) 2026 Miyako Island

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.

    See the LICENSE file for the full license text.
*/

#include "ReShade.fxh"

// -----------------------------------------------------------------------------
// UI
// -----------------------------------------------------------------------------
uniform float UI_TargetPeakNits <
    ui_type = "drag";
    ui_min = 100.0; ui_max = 10000.0; ui_step = 1.0;
    ui_label = "目标峰值亮度";
    ui_tooltip = "设定为当前显示模式下，经过HDR校准得到的峰值亮度\n并且尽可能关闭windows和mpv以及显示设备的映射\n比如将windows和mpv的峰值亮度设置为10000nits，或尽可能大的值（即关闭映射）\n而显示设备尽量选择HGIG或类似的完全关闭HDR映射的模式\n\n如果对自身的显示设备不甚了解\n可以选择日常使用中最暗的那个模式，并在此处填写HDR校准时测得的峰值亮度\n日常使用中亮度表现最暗的模式，通常也是显示设备映射较弱，亮度表现更接近原始PQ曲线的模式\n\n对于PC游戏，建议将游戏内部（或Renodx）的峰值亮度设定为1000nits\n如果显示设备的峰值亮度低于1000nits，则根据实际值设定\n比如显示设备峰值800nits，则游戏内部（或Renodx）的峰值就设定为800nits\n\n如果对某PC游戏的原生HDR映射比较满意\n也可以将游戏内部（或Renodx）的峰值亮度设定为显示设备的峰值亮度\n比如显示设备峰值2000nits，游戏内部（或Renodx）的峰值也设定为2000nits\n此时，该着色器作用于实时高光补偿，而非整体向上映射";
> = 2800.0;

uniform bool UI_EnableHDRCalibration <
    ui_label = "HDR校准";
    ui_tooltip = "开启后暂时以HDR校准图案替换正常画面，关闭后恢复\n\n开启后请微调「目标峰值亮度」，右边的白色长方形内部也会显示同样的亮度数值\n直到右边的亮度数值无法被人眼识别读出为止\n\n比如「目标峰值亮度」设定为550nits，右边也能看到550nits\n此时将「目标峰值亮度」调高到551nits，但右边看不清数字是多少了，那么就在此时完成校准\n如果希望填写一个整数，也可以在校准值的基础上再增加50nits左右";
> = false;

uniform float UI_AverageBrightness <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 100.0; ui_step = 1.0;
    ui_label = "观看环境亮度";
    ui_tooltip = "不改变高光，只调整非高光区域的映射幅度，以适应不同的观看环境\n\n暗室推荐：0~49\n降低该数值，非高光区域的映射幅度降低，与高光之间的对比更加明显\n随着数值进一步降低，高光区域可能出现断层或失真，此时可调低「映射幅度上限」\n数值降为0时，非高光区域维持原始画面，仅高光区域仍按照算法进行上映射\n数值35为1.0.0版本的暗室预设默认\n\n亮室推荐：50～100\n提高该数值，会增强暗部细节在明亮环境下的可辨识度\n数值50为1.0.0版本的亮室预设默认\n\n当勾选「更多选项」中的「显示映射线」，屏幕右上角实时显示映射线状态\n\n\n\n详细说明：\n\n0~49对应「更多选项」中的「自定义三段映射线」四参数：\n第一段线终点的横轴位置：0.9\n第一段线终点的纵轴位置：0~49\n第二段线终点的横轴位置：0.5\n第二段线终点的纵轴位置：50\n\n50~100对应「更多选项」中的「自定义三段映射线」四参数：\n第一段线终点的横轴位置：0.3\n第一段线终点的纵轴位置：50~100\n第二段线终点的横轴位置：0.5\n第二段线终点的纵轴位置：50\n\n当勾选「更多选项」中的「自定义三段映射线」，此处「观看环境亮度」失效";
> = 35.0;

uniform int UI_PeakDetectionMode <
    ui_type = "combo";
    ui_label = "峰值检测模式";
    ui_items =
        "1：最大亮度像素（最自然）\0"
        "2：最大亮度像素+3×3中值（电影和电视剧首选）\0"
        "3：160×90检测点+3×3中值（游戏和通用首选）\0"
        "4：32×32检测点+5×5中值（最生动）\0";
    ui_tooltip = "建议从模式4开始尝试，通常来说数字越小的模式，映射后亮度提升的幅度越小，但是更加自然\n模式1，是1.0.0版本，“暗室 观影”预设所采用的\n模式4，是1.0.0版本，“暗室 游戏和通用”和“亮室 通用”预设所采用的\n\n当勾选「更多选项」中的「OSD：显示原始峰值」，屏幕左上角显示检测到的峰值亮度\n\n\n\n详细说明：\n\n该选项决定原始画面的峰值亮度的检测模式，不同的模式得到的结果也不同\n而着色器会将检测到的结果，尽可能映射到「目标峰值亮度」，这意味着：\n\n模式1：\n最大亮度像素，即画面中亮度最高的单个像素，以该像素的亮度作为画面峰值\n通过该模式得到的映射结果，画面最自然，层次感最好\n但许多HDR内容，其峰值亮度仅由1个像素提供，而画面中真正有一定面积的高光区域，其亮度可能明显更低\n所以采用该模式，经过映射后的画面可能依旧平淡\n相应的，如果设备峰值亮度远大于内容峰值亮度，并且希望获得最自然的映射，可以选择该模式\n\n模式2：\n与模式1类似，但增加3×3中值滤波，可以抑制仅由1～4个像素构成的孤立高光对峰值检测的影响\n折中办法，尽量使画面自然，又避开点高光对映射算法的干扰\n\n模式3：\n只选取画面中160×90=14400个检测点，对这些点施加3×3中值滤波，从而得到峰值亮度\n这种模式会以小概率漏检个别孤立存在且面积较小的高光（它们同时也容易被人眼忽略）\n将更容易被人眼察觉的高光作为映射参考，并映射到「目标峰值亮度」，从而使画面更加生动\n它的缺点在于，被漏掉的高光会被映射到更高的亮度，这可能会引起一些细节过曝，尽管不易被察觉\n\n模式4：\n最生动的模式\n有时映射后的画面依旧暗淡，原因可能是原始内容的高光来自少数像素，可切换至该模式";
> = 3;
// 默认值0对应模式1，默认值1对应模式2，默认值2对应模式3，默认值3对应模式4

uniform float UI_MappingStrengthLimit <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 50.0; ui_step = 1.0;
    ui_label = "映射幅度上限";
    ui_tooltip = "更小的值更加自然，但也更接近原始画面\n更大的值更加生动，但可能使部分高光失真\n\n每增加1个单位，允许增加的映射幅度上限提高0.01PQ\n有时映射后的画面依旧暗淡，原因可能是原始内容过暗，可调高该数值到满意为止";
> = 20.0;

uniform float UI_ColorExpansionStrength <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 50.0; ui_step = 1.0;
    ui_label = "高光色彩增强";
    ui_tooltip = "越亮的像素，色彩增强越多\n推荐值：0~20 （与1.0.0版本的推荐值：0~4，实际效果完全相同）\n完全关闭：0";
> = 0.0;

uniform bool UI_ShowOSD <
    ui_category = "更多选项";
    ui_category_closed = true;
    ui_label = "OSD：显示原始峰值";
    ui_tooltip = "显示原始画面的峰值亮度\n数值取决于当前选择的检测模式，每500毫秒更新一次";
> = false;

uniform float UI_OSDBrightnessNits <
    ui_category = "更多选项";
    ui_type = "slider";
    ui_min = 10.0; ui_max = 500.0; ui_step = 5.0;
    ui_label = "OSD 文本亮度";
    ui_tooltip = "单位：nits";
> = 50.0;

uniform float UI_OSDScale <
    ui_category = "更多选项";
    ui_type = "slider";
    ui_min = 0.5; ui_max = 10.0; ui_step = 0.1;
    ui_label = "OSD 大小";
> = 2.0;

uniform int UI_OSDPosX <
    ui_category = "更多选项";
    ui_type = "slider";
    ui_min = 0; ui_max = 3840; ui_step = 5;
    ui_label = "OSD 在横坐标上的位置";
> = 10;

uniform int UI_OSDPosY <
    ui_category = "更多选项";
    ui_type = "slider";
    ui_min = 0; ui_max = 2160; ui_step = 5;
    ui_label = "OSD 在纵坐标上的位置";
> = 10;

uniform bool UI_UseScRGB <
    ui_category = "更多选项";
    ui_label = "强制scRGB";
    ui_tooltip = "少数HDR游戏采用全局scRGB色彩空间\n勾选后映射恢复正常";
> = false;

uniform int UI_SubtitleMode <
    ui_category = "更多选项";
    ui_type = "combo";
    ui_label = "关闭字幕映射";
    ui_items =
        "不启用\0"
        "关闭字幕映射（黑框白字）\0"
        "关闭字幕映射（黑框白字）+字幕区域亮度降低至50%\0"
        "关闭字幕映射（黑框白字）+字幕区域亮度降低至25%\0";
    ui_tooltip = "通过下方的「字幕区域上下边界」手动划定字幕检测区域\n检测到字幕时，关闭字幕所在区域的映射，使该区域维持原始画面亮度\n也可以选择在关闭映射的同时，将字幕所在区域的亮度降低至原来的50%或25%";
> = 0;

uniform bool UI_ShowSubtitleBounds <
    ui_category = "更多选项";
    ui_label = "关闭字幕映射：显示上下边界";
    ui_tooltip = "显示字幕检测区域的上下边界辅助线，方便调整";
> = false;

uniform float UI_SubtitleTop <
    ui_category = "更多选项";
    ui_type = "slider"; ui_min = 0.0; ui_max = 1.0; ui_step = 0.001;
    ui_label = "字幕区域上边界";
> = 0.759;

uniform float UI_SubtitleBottom <
    ui_category = "更多选项";
    ui_type = "slider"; ui_min = 0.0; ui_max = 1.0; ui_step = 0.001;
    ui_label = "字幕区域下边界";
> = 0.810;

uniform bool UI_ShowMappingCurve <
    ui_category = "更多选项";
    ui_label = "显示映射线";
    ui_tooltip = "在屏幕右上角实时显示当前三段映射线的状态（三段线可能连成一条直线或两段直线）\n横轴为0~1PQ，表示原始画面的PQ编码值范围\n纵轴为0~0.5PQ，表示映射幅度（不是映射后的PQ数值）\n绘图区不显示坐标轴、网格或刻度，仅显示实时变化的三段映射线\n绘图区为宽高比2:1的矩形，并紧贴屏幕右上角\n映射线的最右侧端点，对应原始画面经过峰值检测和时间平滑后的峰值亮度（PQ数值）";
> = false;

uniform float UI_MappingCurveSize <
    ui_category = "更多选项";
    ui_type = "slider";
    ui_min = 5.0; ui_max = 40.0; ui_step = 1.0;
    ui_label = "映射线大小";
    ui_tooltip = "绘图区宽度占屏幕宽度的百分比";
> = 30.0;

uniform float UI_MappingCurveBrightnessNits <
    ui_category = "更多选项";
    ui_type = "slider";
    ui_min = 5.0; ui_max = 500.0; ui_step = 5.0;
    ui_label = "映射线亮度";
    ui_tooltip = "单位：nits";
> = 300.0;

uniform bool UI_EngineeringMode <
    ui_category = "更多选项";
    ui_label = "自定义三段映射线";
    ui_tooltip = "勾选后，使用下方四参数自定义调节映射\n取消勾选，回到上方「观看环境亮度」调节\n\n映射线的横轴和纵轴均为0~1PQ，所有映射幅度相关计算均位于0~1PQ坐标空间，非实际亮度\n\n任意线的起点和终点之间均采用“映射幅度线性增加”：\n映射幅度随原始画面PQ数值线性增加，即原始画面PQ数值每增加相同的PQ数值（横轴），映射幅度也增加相同的PQ数值（纵轴）\n举例：原始画面PQ为0时，映射幅度为0（维持原始纯黑），原始画面PQ为0.5时，映射幅度为0.3（约92nits被映射到1551nits）\n那么在0到0.5之间，原始画面PQ每增加0.1，映射幅度就增加0.06（由此可以计算出原始画面中每个像素经过映射后的输出亮度）\n因此，映射线在PQ坐标空间上，均表现为直线\n\n四参数约束第一段线和第二段线的状态，第三段线的状态由余量自动计算得出";
> = false;

uniform float UI_Mapping1Range <
    ui_category = "更多选项";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
    ui_label = "第一段线终点的横轴位置";
    ui_tooltip ="设定第一段映射线终点在横轴的相对位置（相对于原始画面从纯黑到峰值的全部范围而言，对应数值0~1）\n第一段线的起点为原始画面0PQ（即纯黑）";
> = 0.5;

uniform float UI_Mapping1GainPercent <
    ui_category = "更多选项";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 100.0; ui_step = 1.0;
    ui_label = "第一段线终点的纵轴位置";
    ui_tooltip = "设定第一段映射线终点在纵轴的相对位置（相对于映射幅度从0到最大而言，对应数值0~100）\n数值0表示终点的映射幅度为0，即整个第一段线的原始画面维持不变\n数值50表示终点的映射幅度贴合全范围的“映射幅度线性增加”\n数值100表示终点的映射幅度为「目标峰值亮度」减去原始画面峰值（即“最大”：总可映射量）";
> = 50.0;

uniform float UI_Mapping2Range <
    ui_category = "更多选项";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
    ui_label = "第二段线终点的横轴位置";
    ui_tooltip ="设定第二段映射线终点在横轴的相对位置（相对于原始画面从第一段线终点到峰值的全部范围而言，对应数值0~1）\n第二段线的起点为第一段线的终点";
> = 0.5;

uniform float UI_Mapping2GainPercent <
    ui_category = "更多选项";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 100.0; ui_step = 1.0;
    ui_label = "第二段线终点的纵轴位置";
    ui_tooltip = "设定第二段映射线终点在纵轴的相对位置（相对于映射幅度从第一段终点的映射幅度到最大而言，对应数值0~100）\n数值0表示终点的映射幅度为第一段线终点的映射幅度，即整个第二段线继承第一段线终点的映射幅度，不增加\n数值50表示终点的映射幅度贴合除第一段线以外的全范围的“映射幅度线性增加”\n数值100表示终点的映射幅度为「目标峰值亮度」减去原始画面峰值（即“最大”：总可映射量）";
> = 50.0;

uniform float UI_FrameTime < source = "frametime"; >;

#define PEAK_REFRESH_MS 500.0
#define PEAK_MAPPING_FLOOR_PQ 0.5
#define UI_AdaptationSpeedFall 0.3
#define UI_AdaptationSpeedRise 1.0
#define UI_HDRCalibrationPQOffset 0.010

// -----------------------------------------------------------------------------
// 字幕模块工程参数
// -----------------------------------------------------------------------------
// 字幕检测区域的左边界；右边界由程序自动对称生成（1.0 - 左边界）。
#define SUBTITLE_LEFT_BOUNDARY                 0.01

// 灰度海选：RGB 最大通道值与最小通道值之间的差值上限。
// 聚类阶段以中心像素为基准检查13×13区域（外围各6像素），至少需要3个邻居候选。
#define SUBTITLE_GRAY_MAX_CHANNEL_DIFF         0.009

// 暗点亮度上限（RGB 三通道相加）。
#define SUBTITLE_DARK_RGB_SUM_MAX              0.009

// 高亮邻居亮度下限（RGB 三通道相加）。
#define SUBTITLE_BRIGHT_RGB_SUM_MIN             1.0

// 中央两个正方形格子的聚类灰点数量下限。
#define SUBTITLE_MIN_3X3_POINTS_PER_CENTER_TILE 10u

// 每个格子参与暗点验证的最低样本数量。
#define SUBTITLE_MIN_5X5_SAMPLE_COUNT           1u

// 每个格子的暗点验证通过率下限。
// 暗点验证检查7×7邻域（外围各3像素），亮邻居还需满足灰点聚类条件。
#define SUBTITLE_5X5_PASS_RATIO                 0.01

// -----------------------------------------------------------------------------
// 资源
// -----------------------------------------------------------------------------
texture TexWorkingPQ
{
    Width = BUFFER_WIDTH;
    Height = BUFFER_HEIGHT;
    Format = RGBA16F;
};
sampler SamplerWorkingPQ
{
    Texture = TexWorkingPQ;
    MagFilter = POINT;
    MinFilter = POINT;
};
sampler2D<float4> SamplerWorkingPQCompute
{
    Texture = TexWorkingPQ;
};

// Persistent state for the HDR calibration test.
// R: elapsed time seed; G: previous enabled state; B: selected column; A: selected row.
texture TexHDRCalibrationStateA
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler SamplerHDRCalibrationStateA
{
    Texture = TexHDRCalibrationStateA;
    MagFilter = POINT;
    MinFilter = POINT;
};

texture TexHDRCalibrationStateB
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler SamplerHDRCalibrationStateB
{
    Texture = TexHDRCalibrationStateB;
    MagFilter = POINT;
    MinFilter = POINT;
};

// HDR 亮度映射后的 PQ/BT.2020 图像，供 OSD 最终合成使用。
texture TexMappedPQ
{
    Width = BUFFER_WIDTH;
    Height = BUFFER_HEIGHT;
    Format = RGBA16F;
};
sampler SamplerMappedPQ
{
    Texture = TexMappedPQ;
    MagFilter = POINT;
    MinFilter = POINT;
};

texture TexPeakMax
{
    Width = 1;
    Height = 1;
    Format = R32U;
};
sampler2D<uint> SamplerPeakMax
{
    Texture = TexPeakMax;
};
storage2D<uint> StoragePeakMax
{
    Texture = TexPeakMax;
};

// R = 原始峰值亮度（nits）；G = 时间平滑后的峰值亮度（nits）；
// B = 距离上次检测经过的毫秒数；A = 是否已完成初始化。
texture TexPeakDataA
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler SamplerPeakDataA
{
    Texture = TexPeakDataA;
    MagFilter = POINT;
    MinFilter = POINT;
};
sampler2D<float4> SamplerPeakDataACompute
{
    Texture = TexPeakDataA;
};

texture TexPeakDataB
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler SamplerPeakDataB
{
    Texture = TexPeakDataB;
    MagFilter = POINT;
    MinFilter = POINT;
};

// 字幕灰度海选结果：每个源像素一个 uint 标记。
texture TexSubtitleGrayMask
{
    Width = BUFFER_WIDTH;
    Height = BUFFER_HEIGHT;
    Format = R32U;
};
sampler2D<uint> SamplerSubtitleGrayMask { Texture = TexSubtitleGrayMask; };
storage2D<uint> StorageSubtitleGrayMask { Texture = TexSubtitleGrayMask; };

// 每个源像素的13×13邻域聚类结果；供后续多个阶段复用，避免重复扫描邻域。
texture TexSubtitleClusterMask
{
    Width = BUFFER_WIDTH;
    Height = BUFFER_HEIGHT;
    Format = R32U;
};
sampler2D<uint> SamplerSubtitleClusterMask { Texture = TexSubtitleClusterMask; };
storage2D<uint> StorageSubtitleClusterMask { Texture = TexSubtitleClusterMask; };

// 每个正方形格子的聚类灰点数、暗点样本数和验证通过点数。
// 格子按“左0、右0、左1、右1……”排列。
texture TexSubtitleCount3x3
{
    Width = BUFFER_WIDTH;
    Height = 1;
    Format = R32U;
};
sampler2D<uint> SamplerSubtitleCount3x3 { Texture = TexSubtitleCount3x3; };
storage2D<uint> StorageSubtitleCount3x3 { Texture = TexSubtitleCount3x3; };

texture TexSubtitleCount5x5Samples
{
    Width = BUFFER_WIDTH;
    Height = 1;
    Format = R32U;
};
sampler2D<uint> SamplerSubtitleCount5x5Samples { Texture = TexSubtitleCount5x5Samples; };
storage2D<uint> StorageSubtitleCount5x5Samples { Texture = TexSubtitleCount5x5Samples; };

texture TexSubtitleCount5x5Pass
{
    Width = BUFFER_WIDTH;
    Height = 1;
    Format = R32U;
};
sampler2D<uint> SamplerSubtitleCount5x5Pass { Texture = TexSubtitleCount5x5Pass; };
storage2D<uint> StorageSubtitleCount5x5Pass { Texture = TexSubtitleCount5x5Pass; };

// R=中央启动门槛是否通过；G=每侧完整格子数量。
texture TexSubtitleGate
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler2D<float4> SamplerSubtitleGate { Texture = TexSubtitleGate; };

// 字幕遮罩范围锁定状态：
// TexSubtitleExtentA = 上一帧生效的范围（R=左，G=右，B=0未生效 / 1已锁定 / 2刚消失尾帧维持）
// TexSubtitleExtentB = 当前帧原始判定范围（R=左，G=右，B=当前帧是否有字幕）
// TexSubtitleExtentNext = 本帧更新后的生效范围输出（隔离读写）
texture TexSubtitleExtentA
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler2D<float4> SamplerSubtitleExtentA { Texture = TexSubtitleExtentA; };

texture TexSubtitleExtentB
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler2D<float4> SamplerSubtitleExtentB { Texture = TexSubtitleExtentB; };

texture TexSubtitleExtentNext
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler2D<float4> SamplerSubtitleExtentNext { Texture = TexSubtitleExtentNext; };

// -----------------------------------------------------------------------------
// scRGB
// -----------------------------------------------------------------------------
float PQ2Nits(float pq)
{
    pq = saturate(pq);
    const float m1 = 0.1593017578125;
    const float m2 = 78.84375;
    const float c1 = 0.8359375;
    const float c2 = 18.8515625;
    const float c3 = 18.6875;

    float p = pow(pq, 1.0 / m2);
    float numerator = max(p - c1, 0.0);
    float denominator = max(c2 - c3 * p, 1e-6);
    return pow(numerator / denominator, 1.0 / m1) * 10000.0;
}

float Nits2PQ(float nits)
{
    nits = saturate(nits / 10000.0);
    const float m1 = 0.1593017578125;
    const float m2 = 78.84375;
    const float c1 = 0.8359375;
    const float c2 = 18.8515625;
    const float c3 = 18.6875;

    float p = pow(nits, m1);
    return pow((c1 + c2 * p) / (1.0 + c3 * p), m2);
}

float3 Linear709To2020(float3 c)
{
    return float3(
        0.6274040 * c.r + 0.3292820 * c.g + 0.0433136 * c.b,
        0.0690970 * c.r + 0.9195400 * c.g + 0.0113612 * c.b,
        0.0163916 * c.r + 0.0880132 * c.g + 0.8955950 * c.b
    );
}

float3 Linear2020To709(float3 c)
{
    return float3(
         1.6604910 * c.r - 0.5876411 * c.g - 0.0728499 * c.b,
        -0.1245505 * c.r + 1.1328999 * c.g - 0.0083494 * c.b,
        -0.0181508 * c.r - 0.1005789 * c.g + 1.1187297 * c.b
    );
}

float3 ScRGBToPQ2020(float3 sc)
{
    float3 linear2020 = Linear709To2020(sc * 80.0);
    return float3(
        Nits2PQ(max(linear2020.r, 0.0)),
        Nits2PQ(max(linear2020.g, 0.0)),
        Nits2PQ(max(linear2020.b, 0.0))
    );
}

float3 PQ2020ToScRGB(float3 pq)
{
    float3 linear2020 = float3(
        PQ2Nits(pq.r),
        PQ2Nits(pq.g),
        PQ2Nits(pq.b)
    );
    return Linear2020To709(linear2020) / 80.0;
}

float GetPixelLuminanceNits(float3 pqColor)
{
    float3 linearNits = float3(
        PQ2Nits(pqColor.r),
        PQ2Nits(pqColor.g),
        PQ2Nits(pqColor.b)
    );
    return max(dot(linearNits, float3(0.2627, 0.6780, 0.0593)), 0.0);
}

void PS_InputToPQ(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outColor : SV_Target)
{
    float4 src = tex2D(ReShade::BackBuffer, texcoord);
    outColor = UI_UseScRGB
        ? float4(ScRGBToPQ2020(src.rgb), src.a)
        : src;
}

// -----------------------------------------------------------------------------
// 字幕
// -----------------------------------------------------------------------------
void GetSubtitleBounds(out int leftX, out int rightX, out int topY, out int bottomY)
{
    leftX = (int)floor(SUBTITLE_LEFT_BOUNDARY * BUFFER_WIDTH);
    rightX = BUFFER_WIDTH - leftX;
    topY = (int)floor(saturate(min(UI_SubtitleTop, UI_SubtitleBottom)) * BUFFER_HEIGHT);
    bottomY = (int)ceil(saturate(max(UI_SubtitleTop, UI_SubtitleBottom)) * BUFFER_HEIGHT);
    leftX = clamp(leftX, 0, BUFFER_WIDTH);
    rightX = clamp(rightX, 0, BUFFER_WIDTH);
    topY = clamp(topY, 0, BUFFER_HEIGHT);
    bottomY = clamp(bottomY, 0, BUFFER_HEIGHT);
}

// 返回像素所属格子。side=0为左侧，side=1为右侧；distance=从中央向外的格子序号。
bool GetSubtitleTileInfo(int2 pixelPos, out uint tileID, out uint side, out uint distance, out uint tileCount)
{
    tileID = 0u;
    side = 0u;
    distance = 0u;
    tileCount = 0u;

    int leftX, rightX, topY, bottomY;
    GetSubtitleBounds(leftX, rightX, topY, bottomY);

    int tileSize = bottomY - topY;
    int centerX = BUFFER_WIDTH / 2;
    if (tileSize <= 0 || pixelPos.x < leftX || pixelPos.x >= rightX ||
        pixelPos.y < topY || pixelPos.y >= bottomY)
        return false;

    int leftTiles = (centerX - leftX) / tileSize;
    int rightTiles = (rightX - centerX) / tileSize;
    int count = min(leftTiles, rightTiles);

    // 中央左右两个完整正方形无法同时容纳时，整轮字幕识别无效。
    if (count < 1)
        return false;

    if (pixelPos.x < centerX)
    {
        side = 0u;
        distance = (uint)((centerX - 1 - pixelPos.x) / tileSize);
    }
    else
    {
        side = 1u;
        distance = (uint)((pixelPos.x - centerX) / tileSize);
    }

    if (distance >= (uint)count)
        return false;

    tileCount = (uint)count;
    tileID = distance * 2u + side;
    return true;
}

bool IsSubtitleDetectionPixel(int2 pixelPos)
{
    int leftX, rightX, topY, bottomY;
    GetSubtitleBounds(leftX, rightX, topY, bottomY);
    return pixelPos.x >= leftX && pixelPos.x < rightX &&
           pixelPos.y >= topY && pixelPos.y < bottomY;
}

// 峰值检测排除字幕检测区域。
bool IsSubtitlePeakCenterExcluded(int2 pixelPos)
{
    return UI_SubtitleMode >= 1 && IsSubtitleDetectionPixel(pixelPos);
}

bool IsSubtitleGrayCandidate(float3 rgb)
{
    float hi = max(rgb.r, max(rgb.g, rgb.b));
    float lo = min(rgb.r, min(rgb.g, rgb.b));
    return (hi - lo) < SUBTITLE_GRAY_MAX_CHANNEL_DIFF;
}

void CS_SubtitleGrayScan(uint3 DTID : SV_DispatchThreadID)
{
    if (UI_SubtitleMode < 1 ||
        DTID.x >= BUFFER_WIDTH || DTID.y >= BUFFER_HEIGHT)
        return;

    int2 p = int2(DTID.xy);
    int leftX, rightX, topY, bottomY;
    GetSubtitleBounds(leftX, rightX, topY, bottomY);

    // 额外计算检测矩形外围像素，供边缘聚类统计使用。
    bool inExpandedArea =
        p.x >= leftX - 6 && p.x < rightX + 6 &&
        p.y >= topY - 6 && p.y < bottomY + 6;

    uint candidate = 0u;
    if (inExpandedArea)
    {
        float3 rgb = tex2Dfetch(SamplerWorkingPQCompute, p).rgb;
        candidate = IsSubtitleGrayCandidate(rgb) ? 1u : 0u;
    }
    tex2Dstore(StorageSubtitleGrayMask, p, candidate);
}

void CS_ResetSubtitleStats(uint3 DTID : SV_DispatchThreadID)
{
    if (UI_SubtitleMode < 1 || DTID.y != 0 || DTID.x >= BUFFER_WIDTH)
        return;

    tex2Dstore(StorageSubtitleCount3x3, int2(DTID.x, 0), 0u);
    tex2Dstore(StorageSubtitleCount5x5Samples, int2(DTID.x, 0), 0u);
    tex2Dstore(StorageSubtitleCount5x5Pass, int2(DTID.x, 0), 0u);
}

// 13×13邻域聚类：中心像素自身为灰度候选，且周围至少存在3个灰度候选像素。
bool ComputeSubtitleClusteredGrayPixel(int2 p)
{
    if (tex2Dfetch(SamplerSubtitleGrayMask, p) == 0u)
        return false;

    uint neighborCount = 0u;
    [loop]
    for (int dy = -6; dy <= 6; ++dy)
    {
        [loop]
        for (int dx = -6; dx <= 6; ++dx)
        {
            if (dx == 0 && dy == 0)
                continue;

            int2 q = p + int2(dx, dy);
            if (q.x >= 0 && q.y >= 0 &&
                q.x < BUFFER_WIDTH && q.y < BUFFER_HEIGHT)
            {
                neighborCount += tex2Dfetch(SamplerSubtitleGrayMask, q) != 0u ? 1u : 0u;
                if (neighborCount >= 3u)
                    return true;
            }
        }
    }

    return false;
}

void CS_SubtitleClusterScan(uint3 DTID : SV_DispatchThreadID)
{
    if (UI_SubtitleMode < 1 ||
        DTID.x >= BUFFER_WIDTH || DTID.y >= BUFFER_HEIGHT)
        return;

    int2 p = int2(DTID.xy);
    uint clustered = ComputeSubtitleClusteredGrayPixel(p) ? 1u : 0u;
    tex2Dstore(StorageSubtitleClusterMask, p, clustered);
}

bool IsSubtitleClusteredGrayPixel(int2 p)
{
    return tex2Dfetch(SamplerSubtitleClusterMask, p) != 0u;
}

void CS_Subtitle3x3Scan(uint3 DTID : SV_DispatchThreadID)
{
    if (UI_SubtitleMode < 1 ||
        DTID.x >= BUFFER_WIDTH || DTID.y >= BUFFER_HEIGHT)
        return;

    int2 p = int2(DTID.xy);
    uint tileID, side, distance, tileCount;
    if (GetSubtitleTileInfo(p, tileID, side, distance, tileCount) &&
        IsSubtitleClusteredGrayPixel(p))
    {
        atomicAdd(StorageSubtitleCount3x3, int2((int)tileID, 0), 1u);
    }
}

void PS_SubtitleGate(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    if (UI_SubtitleMode < 1)
    {
        outData = 0.0;
        return;
    }

    int leftX, rightX, topY, bottomY;
    GetSubtitleBounds(leftX, rightX, topY, bottomY);
    int tileSize = bottomY - topY;
    int centerX = BUFFER_WIDTH / 2;
    int tileCount = tileSize > 0
        ? min((centerX - leftX) / tileSize, (rightX - centerX) / tileSize)
        : 0;

    if (tileCount < 1)
    {
        outData = 0.0;
        return;
    }

    uint leftCount = tex2Dfetch(SamplerSubtitleCount3x3, int2(0, 0));
    uint rightCount = tex2Dfetch(SamplerSubtitleCount3x3, int2(1, 0));
    bool ready =
        leftCount >= SUBTITLE_MIN_3X3_POINTS_PER_CENTER_TILE &&
        rightCount >= SUBTITLE_MIN_3X3_POINTS_PER_CENTER_TILE;

    outData = float4(ready ? 1.0 : 0.0, (float)tileCount, 0.0, 0.0);
}

// 暗点验证实际扫描7×7邻域；候选亮邻居还需通过13×13灰点聚类缓存。
bool IsSubtitle5x5BrightNeighbor(int2 p)
{
    if (p.x < 0 || p.y < 0 || p.x >= BUFFER_WIDTH || p.y >= BUFFER_HEIGHT)
        return false;

    if (!IsSubtitleDetectionPixel(p))
        return false;

    float3 rgb = tex2Dfetch(SamplerWorkingPQCompute, p).rgb;
    if ((rgb.r + rgb.g + rgb.b) <= SUBTITLE_BRIGHT_RGB_SUM_MIN)
        return false;

    return IsSubtitleClusteredGrayPixel(p);
}

void CS_Subtitle5x5Scan(uint3 DTID : SV_DispatchThreadID)
{
    if (UI_SubtitleMode < 1 ||
        DTID.x >= BUFFER_WIDTH || DTID.y >= BUFFER_HEIGHT)
        return;

    float4 gate = tex2Dfetch(SamplerSubtitleGate, int2(0, 0));
    if (gate.r < 0.5)
        return;

    int2 p = int2(DTID.xy);
    uint tileID, side, distance, tileCount;
    if (!GetSubtitleTileInfo(p, tileID, side, distance, tileCount))
        return;

    float3 centerRGB = tex2Dfetch(SamplerWorkingPQCompute, p).rgb;
    float centerSum = centerRGB.r + centerRGB.g + centerRGB.b;
    if (centerSum > SUBTITLE_DARK_RGB_SUM_MAX)
        return;

    if (!IsSubtitleClusteredGrayPixel(p))
        return;

    atomicAdd(StorageSubtitleCount5x5Samples, int2((int)tileID, 0), 1u);

    bool hasBrightNeighbor = false;
    // 7×7邻域（不含中心像素）。
    [loop]
    for (int dy = -3; dy <= 3; ++dy)
    {
        [loop]
        for (int dx = -3; dx <= 3; ++dx)
        {
            if (dx == 0 && dy == 0)
                continue;

            if (IsSubtitle5x5BrightNeighbor(p + int2(dx, dy)))
            {
                hasBrightNeighbor = true;
                break;
            }
        }
        if (hasBrightNeighbor)
            break;
    }

    if (hasBrightNeighbor)
        atomicAdd(StorageSubtitleCount5x5Pass, int2((int)tileID, 0), 1u);
}

bool IsSubtitleTileText(uint tileID)
{
    uint sampleCount = tex2Dfetch(SamplerSubtitleCount5x5Samples, int2((int)tileID, 0));
    if (sampleCount < SUBTITLE_MIN_5X5_SAMPLE_COUNT || sampleCount == 0u)
        return false;

    uint passCount = tex2Dfetch(SamplerSubtitleCount5x5Pass, int2((int)tileID, 0));
    float ratio = (float)passCount / (float)sampleCount;
    return ratio >= SUBTITLE_5X5_PASS_RATIO;
}

// 计算当前帧的原始字幕判定与范围；锁定状态由 PS_UpdateSubtitleLock 推进。
void PS_SubtitleResolve(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    outData = 0.0;
    if (UI_SubtitleMode < 1)
        return;

    float4 gate = tex2Dfetch(SamplerSubtitleGate, int2(0, 0));
    if (gate.r < 0.5)
        return;

    uint tileCount = (uint)gate.g;
    bool leftCenterText = IsSubtitleTileText(0u);
    bool rightCenterText = IsSubtitleTileText(1u);

    // 中央格子双重验证均未通过时，当前帧判定为“无字幕”。
    if (!leftCenterText && !rightCenterText)
        return;

    uint leftExtent = 0u;
    uint rightExtent = 0u;

    if (leftCenterText)
    {
        leftExtent = 1u;
        [loop]
        for (uint d = 1u; d < tileCount; ++d)
        {
            if (!IsSubtitleTileText(d * 2u))
                break;
            leftExtent = d + 1u;
        }
    }

    if (rightCenterText)
    {
        rightExtent = 1u;
        [loop]
        for (uint d = 1u; d < tileCount; ++d)
        {
            if (!IsSubtitleTileText(d * 2u + 1u))
                break;
            rightExtent = d + 1u;
        }
    }

    // B=1 表示当前帧判定为“有字幕”。
    outData = float4((float)leftExtent, (float)rightExtent, 1.0, 0.0);
}

// 维护帧间锁定的遮罩范围：
// - 当前帧有字幕：若上一帧处于持续锁定（prev.b == 1.0）则保持上一帧范围，否则采用本帧新范围，状态置为 1.0。
// - 当前帧无字幕：若上一帧处于持续锁定（prev.b == 1.0），则本帧仍视为无字幕，但多维持一帧原范围，状态置为 2.0；
//   若上一帧已是尾帧（prev.b == 2.0）或未锁定（prev.b == 0.0），则解除遮罩（0, 0, 0.0）。
void PS_UpdateSubtitleLock(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    if (UI_SubtitleMode < 1)
    {
        outData = 0.0;
        return;
    }

    float4 curr = tex2D(SamplerSubtitleExtentB, float2(0.5, 0.5));
    float4 prev = tex2D(SamplerSubtitleExtentA, float2(0.5, 0.5));

    bool currHasSubtitle = (curr.b >= 0.5);
    bool prevActiveLocked = (prev.b >= 0.5 && prev.b < 1.5);

    if (currHasSubtitle)
    {
        if (prevActiveLocked)
        {
            outData = float4(prev.r, prev.g, 1.0, 0.0);
        }
        else
        {
            outData = float4(curr.r, curr.g, 1.0, 0.0);
        }
        return;
    }

    // 当前帧判定为无字幕：仅在刚从锁定状态转入无字幕的第一帧多维持一帧遮罩。
    if (prevActiveLocked)
    {
        outData = float4(prev.r, prev.g, 2.0, 0.0);
    }
    else
    {
        outData = 0.0;
    }
}

void PS_CopySubtitleExtent(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    outData = tex2D(SamplerSubtitleExtentNext, float2(0.5, 0.5));
}

// 整格遮罩：凡处于锁定或刚消失尾帧维持状态的范围，全格像素施加遮罩；否则不施加遮罩。
bool IsSubtitleMaskPixel(int2 pixelPos)
{
    if (UI_SubtitleMode < 1)
        return false;

    float4 extent = tex2Dfetch(SamplerSubtitleExtentA, int2(0, 0));
    if (extent.b < 0.5)
        return false;

    uint tileID, side, distance, tileCount;
    if (!GetSubtitleTileInfo(pixelPos, tileID, side, distance, tileCount))
        return false;

    uint selectedExtent = side == 0u ? (uint)extent.r : (uint)extent.g;
    return distance < selectedExtent;
}

// -----------------------------------------------------------------------------
// 峰值检测
// -----------------------------------------------------------------------------
bool PeakRefreshDue()
{
    float4 state = tex2Dfetch(SamplerPeakDataACompute, int2(0, 0));
    return (state.a < 0.5) || (state.b + UI_FrameTime >= PEAK_REFRESH_MS);
}

float GetPixelLuminanceAt(int2 pixelPos)
{
    float3 rgb = tex2Dfetch(SamplerWorkingPQCompute, pixelPos).rgb;
    return GetPixelLuminanceNits(rgb);
}

float GetMedian3x3LuminanceNits(int2 center)
{
    if (center.x < 1 || center.y < 1 ||
        center.x >= BUFFER_WIDTH - 1 ||
        center.y >= BUFFER_HEIGHT - 1)
    {
        return 0.0;
    }

    float values[9];
    int index = 0;

    [unroll]
    for (int dy = -1; dy <= 1; ++dy)
    {
        [unroll]
        for (int dx = -1; dx <= 1; ++dx)
        {
            values[index++] = GetPixelLuminanceAt(center + int2(dx, dy));
        }
    }

    // 降序部分选择排序，values[4] 为 9 个样本的中值。
    [unroll]
    for (int i = 0; i < 5; ++i)
    {
        [unroll]
        for (int j = i + 1; j < 9; ++j)
        {
            if (values[j] > values[i])
            {
                float temp = values[i];
                values[i] = values[j];
                values[j] = temp;
            }
        }
    }

    return values[4];
}

float GetMedian5x5LuminanceNits(int2 center)
{
    if (center.x < 2 || center.y < 2 ||
        center.x >= BUFFER_WIDTH - 2 ||
        center.y >= BUFFER_HEIGHT - 2)
    {
        return 0.0;
    }

    float values[25];
    int index = 0;

    [loop]
    for (int dy = -2; dy <= 2; ++dy)
    {
        [loop]
        for (int dx = -2; dx <= 2; ++dx)
        {
            values[index++] = GetPixelLuminanceAt(center + int2(dx, dy));
        }
    }

    // 部分选择排序：values[12] 为 25 个样本的中值。
    [loop]
    for (int i = 0; i < 13; ++i)
    {
        [loop]
        for (int j = i + 1; j < 25; ++j)
        {
            if (values[j] > values[i])
            {
                float temp = values[i];
                values[i] = values[j];
                values[j] = temp;
            }
        }
    }

    return values[12];
}

void CS_ResetPeak(uint3 DTID : SV_DispatchThreadID)
{
    if (DTID.x != 0 || DTID.y != 0 || !PeakRefreshDue())
        return;

    tex2Dstore(StoragePeakMax, int2(0, 0), 0u);
}

groupshared uint GroupPeakMilliNits[64];

void CS_ScanPeak(
    uint3 GID  : SV_GroupID,
    uint3 GTID : SV_GroupThreadID,
    uint3 DTID : SV_DispatchThreadID)
{
    if (!PeakRefreshDue())
        return;

    uint mode = (uint)UI_PeakDetectionMode;

    if (mode == 2 && (GID.x >= 20 || GID.y >= 12))
        return;

    if (mode == 3 && (GID.x >= 4 || GID.y >= 4))
        return;

    uint lane = GTID.x + GTID.y * 8;
    float peakNits = 0.0;

    if (mode == 0)
    {
        if (DTID.x < BUFFER_WIDTH && DTID.y < BUFFER_HEIGHT)
        {
            int2 center = int2(DTID.xy);
            if (!IsSubtitlePeakCenterExcluded(center))
                peakNits = GetPixelLuminanceAt(center);
        }
    }
    else if (mode == 1)
    {
        if (DTID.x < BUFFER_WIDTH && DTID.y < BUFFER_HEIGHT)
        {
            int2 center = int2(DTID.xy);
            if (!IsSubtitlePeakCenterExcluded(center))
                peakNits = GetMedian3x3LuminanceNits(center);
        }
    }
    else if (mode == 2)
    {
        if (DTID.x < 160 && DTID.y < 90)
        {
            int2 center = int2(
                (DTID.x * (BUFFER_WIDTH - 1)) / 159,
                (DTID.y * (BUFFER_HEIGHT - 1)) / 89
            );
            if (!IsSubtitlePeakCenterExcluded(center))
                peakNits = GetMedian3x3LuminanceNits(center);
        }
    }
    else // mode == 3
    {
        if (DTID.x < 32 && DTID.y < 32)
        {
            int2 center = int2(
                min((DTID.x * BUFFER_WIDTH) / 31, BUFFER_WIDTH - 1),
                min((DTID.y * BUFFER_HEIGHT) / 31, BUFFER_HEIGHT - 1)
            );
            if (!IsSubtitlePeakCenterExcluded(center))
                peakNits = GetMedian5x5LuminanceNits(center);
        }
    }

    GroupPeakMilliNits[lane] =
        (uint)(max(peakNits, 0.0) * 1000.0 + 0.5);
    barrier();

    [unroll]
    for (uint stride = 32; stride > 0; stride >>= 1)
    {
        if (lane < stride)
        {
            GroupPeakMilliNits[lane] = max(
                GroupPeakMilliNits[lane],
                GroupPeakMilliNits[lane + stride]
            );
        }
        barrier();
    }

    if (lane == 0)
        atomicMax(StoragePeakMax, int2(0, 0), GroupPeakMilliNits[0]);
}

void PS_AnalyzePeak(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    float4 state = tex2D(SamplerPeakDataA, float2(0.5, 0.5));

    float rawPeakNits = state.r;
    float smoothedPeakNits = state.g;
    float elapsed = state.b + UI_FrameTime;

    bool firstUpdate = (state.a < 0.5);

    if (firstUpdate || elapsed >= PEAK_REFRESH_MS)
    {
        rawPeakNits =
            (float)tex2Dfetch(SamplerPeakMax, int2(0, 0)) / 1000.0;
        elapsed = 0.0;
    }

    float mappingRawPeakNits = max(
        rawPeakNits,
        PQ2Nits(PEAK_MAPPING_FLOOR_PQ)
    );

    if (firstUpdate)
    {
        smoothedPeakNits = mappingRawPeakNits;
    }
    else
    {
        float deltaSec = max(UI_FrameTime * 0.001, 0.001);
        float adaptSpeed = (mappingRawPeakNits > smoothedPeakNits)
            ? UI_AdaptationSpeedRise
            : UI_AdaptationSpeedFall;
        float alpha = 1.0 - exp(-deltaSec * adaptSpeed);

        smoothedPeakNits = lerp(
            smoothedPeakNits,
            mappingRawPeakNits,
            alpha
        );
    }

    outData = float4(rawPeakNits, smoothedPeakNits, elapsed, 1.0);
}

void PS_CopyPeakData(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    outData = tex2D(SamplerPeakDataB, float2(0.5, 0.5));
}

// -----------------------------------------------------------------------------
// 高光色彩增强
// -----------------------------------------------------------------------------
float3 PQToLMSPrime(float3 pq)
{
    float3 rgb = float3(
        PQ2Nits(saturate(pq.r)),
        PQ2Nits(saturate(pq.g)),
        PQ2Nits(saturate(pq.b))
    );

    float3 lms;
    lms.r = 0.412109375 * rgb.r + 0.523925781 * rgb.g + 0.063964844 * rgb.b;
    lms.g = 0.166748047 * rgb.r + 0.720458984 * rgb.g + 0.112792969 * rgb.b;
    lms.b = 0.024169922 * rgb.r + 0.075439453 * rgb.g + 0.900390625 * rgb.b;

    return float3(Nits2PQ(lms.r), Nits2PQ(lms.g), Nits2PQ(lms.b));
}

float3 LMSPrimeToICtCp(float3 lmsP)
{
    return float3(
        0.5 * lmsP.r + 0.5 * lmsP.g,
        1.61376953125 * lmsP.r - 3.323486328125 * lmsP.g + 1.709716796875 * lmsP.b,
        4.378173828125 * lmsP.r - 4.24560546875 * lmsP.g - 0.132568359375 * lmsP.b
    );
}

float3 ICtCpToLMSPrime(float3 ictcp)
{
    float I = ictcp.x;
    float Ct = ictcp.y;
    float Cp = ictcp.z;

    return float3(
        I + 0.0086090370379328 * Ct + 0.111029625003026 * Cp,
        I - 0.0086090370379328 * Ct - 0.111029625003026 * Cp,
        I + 0.560031335710679 * Ct - 0.320627174987319 * Cp
    );
}

float3 ICtCpToLinearRGB(float3 ictcp)
{
    float3 lmsPQ = saturate(ICtCpToLMSPrime(ictcp));
    float3 lms = float3(
        PQ2Nits(lmsPQ.r),
        PQ2Nits(lmsPQ.g),
        PQ2Nits(lmsPQ.b)
    );

    // 精确逆转上面的 BT.2020 RGB -> LMS 矩阵。
    float3 rgb;
    rgb.r =  3.436606694 * lms.r - 2.50645212  * lms.g + 0.06984542  * lms.b;
    rgb.g = -0.79132956  * lms.r + 1.98360045  * lms.g - 0.19227090  * lms.b;
    rgb.b = -0.02594990  * lms.r - 0.09891371  * lms.g + 1.12486361  * lms.b;
    return rgb;
}

float3 PQRGB_to_ICtCp(float3 pq)
{
    return LMSPrimeToICtCp(PQToLMSPrime(pq));
}

float GetLinearLuminance(float3 rgbLinear)
{
    return 0.2627 * rgbLinear.r +
           0.6780 * rgbLinear.g +
           0.0593 * rgbLinear.b;
}

float3 ApplyColorExpansion(float3 pq, float deltaPQ, float targetY)
{
    if (UI_ColorExpansionStrength <= 0.0 || deltaPQ <= 0.0)
        return pq;

    float3 ictcp = PQRGB_to_ICtCp(pq);
    // UI 0–50 对应旧版系数 0–10，保持原算法的强度关系。
    float legacyStrength = UI_ColorExpansionStrength * 0.2;
    float gain = 1.0 + legacyStrength * deltaPQ * 0.5;
    ictcp.y *= gain;
    ictcp.z *= gain;

    // LMS'在逆变换后限制于合法PQ范围；RGB暂不裁切，先恢复目标亮度。
    float3 expandedLinear = ICtCpToLinearRGB(ictcp);
    float currentY = GetLinearLuminance(expandedLinear);
    if (currentY <= 0.00001 || targetY <= 0.00001)
        return pq;

    expandedLinear *= targetY / currentY;
    expandedLinear = clamp(expandedLinear, 0.0, 10000.0);

    return float3(
        Nits2PQ(expandedLinear.r),
        Nits2PQ(expandedLinear.g),
        Nits2PQ(expandedLinear.b)
    );
}

// -----------------------------------------------------------------------------
// 映射
// -----------------------------------------------------------------------------
float GetSegmentEndDelta(
    float startDelta,
    float baselineDelta,
    float maxAllowedDelta,
    float gainPercent)
{
    float gain = saturate(gainPercent / 100.0);

    if (gain <= 0.5)
        return lerp(startDelta, baselineDelta, gain * 2.0);

    return lerp(baselineDelta, maxAllowedDelta, (gain - 0.5) * 2.0);
}

float GetSegmentedPQDelta(
    float inputPQY,
    float P,
    float T,
    float totalBudget,
    float mapping1Range,
    float mapping1GainPercent,
    float mapping2Range,
    float mapping2GainPercent)
{
    if (P <= 0.0 || P >= T || totalBudget <= 0.0)
        return 0.0;

    const float EPSILON = 1e-6;

    // 第一段：范围为 [0, q1]。范围为0时整段跳过，不消耗预算。
    float q1 = P * saturate(mapping1Range);
    bool hasSegment1 = q1 > EPSILON;
    float n1 = 0.0;

    if (hasSegment1)
    {
        float firstRatio = saturate(q1 / P);
        float baselineDelta1 = totalBudget * firstRatio;
        n1 = GetSegmentEndDelta(
            0.0,
            baselineDelta1,
            totalBudget,
            mapping1GainPercent
        );
    }

    // 第二段：只分配第一段之后的剩余预算；范围为0时跳过。
    float q2 = q1 + (P - q1) * saturate(mapping2Range);
    bool hasSegment2 = (q2 - q1) > EPSILON;
    float n2 = n1;

    if (hasSegment2)
    {
        float remainingBudget1 = max(totalBudget - n1, 0.0);
        float secondRatio = saturate((q2 - q1) / max(P - q1, EPSILON));
        float baselineDelta2 = remainingBudget1 * secondRatio;
        float localDelta2 = GetSegmentEndDelta(
            0.0,
            baselineDelta2,
            remainingBudget1,
            mapping2GainPercent
        );
        n2 = n1 + localDelta2;
    }

    // 第三段仅在P之后仍有有效输入区间时存在；它消耗剩余预算并自然到达总预算终点。
    bool hasSegment3 = (P - q2) > EPSILON;
    float n3 = n2;
    if (hasSegment3)
    {
        float remainingBudget2 = max(totalBudget - n2, 0.0);
        n3 = n2 + remainingBudget2;
    }

    float delta;
    if (hasSegment1 && inputPQY <= q1)
    {
        float t1 = saturate(inputPQY / q1);
        delta = lerp(0.0, n1, t1);
    }
    else if (hasSegment2 && inputPQY <= q2)
    {
        float t2 = saturate((inputPQY - q1) / (q2 - q1));
        delta = lerp(n1, n2, t2);
    }
    else if (hasSegment3 && inputPQY <= P)
    {
        float t3 = saturate((inputPQY - q2) / (P - q2));
        delta = lerp(n2, n3, t3);
    }
    else
    {
        // 超过P继续使用第三段终点增幅；若第三段不存在，则沿用最后有效段终点。
        delta = n3;
    }

    return max(delta, 0.0);
}

// 映射参数共享接口
// 映射主模块与映射线段可视化共用同一组平滑峰值、预算及三段参数。
void GetCurrentMappingParameters(
    out float P,
    out float T,
    out float totalBudget,
    out float mapping1Range,
    out float mapping1GainPercent,
    out float mapping2Range,
    out float mapping2GainPercent)
{
    float mappingPeakNits = tex2D(
        SamplerPeakDataA,
        float2(0.5, 0.5)
    ).g;

    P = max(
        Nits2PQ(max(mappingPeakNits, 0.0)),
        PEAK_MAPPING_FLOOR_PQ
    );
    T = Nits2PQ(UI_TargetPeakNits) - 0.005;
    totalBudget = min(T - P, UI_MappingStrengthLimit * 0.01);

    if (UI_EngineeringMode)
    {
        mapping1Range = UI_Mapping1Range;
        mapping1GainPercent = UI_Mapping1GainPercent;
        mapping2Range = UI_Mapping2Range;
        mapping2GainPercent = UI_Mapping2GainPercent;
    }
    else
    {
        mapping1Range = (UI_AverageBrightness <= 50.0) ? 0.9 : 0.3;
        mapping1GainPercent = UI_AverageBrightness;
        mapping2Range = 0.5;
        mapping2GainPercent = 50.0;
    }
}

void PS_PQBrightnessMap(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outColor : SV_Target)
{
    float4 source = tex2D(SamplerWorkingPQ, texcoord);
    float3 pqRGB = source.rgb;

    if (IsSubtitleMaskPixel(int2(pos.xy)))
    {
        // 模式1：仅关闭字幕区域映射；模式2/3：在关闭映射的同时降低线性亮度。
        if (UI_SubtitleMode == 2 || UI_SubtitleMode == 3)
        {
            float subtitleBrightnessScale = (UI_SubtitleMode == 2) ? 0.5 : 0.25;
            float3 subtitleLinearNits = float3(
                PQ2Nits(pqRGB.r),
                PQ2Nits(pqRGB.g),
                PQ2Nits(pqRGB.b)
            );
            subtitleLinearNits *= subtitleBrightnessScale;

            float3 subtitlePQ = float3(
                Nits2PQ(max(subtitleLinearNits.r, 0.0)),
                Nits2PQ(max(subtitleLinearNits.g, 0.0)),
                Nits2PQ(max(subtitleLinearNits.b, 0.0))
            );
            outColor = float4(subtitlePQ, source.a);
        }
        else
        {
            outColor = source;
        }
        return;
    }

    float P, T, totalBudget;
    float mapping1Range, mapping1GainPercent;
    float mapping2Range, mapping2GainPercent;
    GetCurrentMappingParameters(
        P, T, totalBudget,
        mapping1Range, mapping1GainPercent,
        mapping2Range, mapping2GainPercent
    );

    if (P <= 0.0 || P >= T)
    {
        outColor = source;
        return;
    }

    float Y1 = GetPixelLuminanceNits(pqRGB);
    if (Y1 <= 1e-6)
    {
        outColor = source;
        return;
    }

    float inputPQY = Nits2PQ(Y1);
    // 映射预算与三段参数已由共享接口取得；线段可视化调用同一接口。
    float deltaPQ = GetSegmentedPQDelta(
        inputPQY,
        P,
        T,
        totalBudget,
        mapping1Range,
        mapping1GainPercent,
        mapping2Range,
        mapping2GainPercent
    );

    if (deltaPQ <= 0.0)
    {
        outColor = source;
        return;
    }

    float mappedPQY = inputPQY + deltaPQ;
    float mappedY = PQ2Nits(mappedPQY);
    float scaleY = mappedY / max(Y1, 1e-6);

    float3 linearNits = float3(
        PQ2Nits(pqRGB.r),
        PQ2Nits(pqRGB.g),
        PQ2Nits(pqRGB.b)
    );
    float3 mappedLinear = linearNits * scaleY;

    float3 mappedPQ = float3(
        Nits2PQ(max(mappedLinear.r, 0.0)),
        Nits2PQ(max(mappedLinear.g, 0.0)),
        Nits2PQ(max(mappedLinear.b, 0.0))
    );

    mappedPQ = min(mappedPQ, float3(1.0, 1.0, 1.0));
    mappedPQ = ApplyColorExpansion(mappedPQ, deltaPQ, mappedY);
    outColor = float4(mappedPQ, source.a);
}

// -----------------------------------------------------------------------------
// OSD
// -----------------------------------------------------------------------------
float dfSegment(float2 p, float2 a, float2 b)
{
    float2 pa = p - a, ba = b - a;
    float h = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-5), 0.0, 1.0);
    return length(pa - ba * h);
}

float sdRoundedBox(float2 p, float2 b, float r)
{
    float2 q = abs(p) - b + r;
    return min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - r;
}

float DrawVectorChar(int charID, float2 p)
{
    float d = 1e5;

    if (charID == 0) {
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.2, 0.05)));
    }
    else if (charID == 1) {
        d = min(d, dfSegment(p, float2(0.5, 0.05), float2(0.5, 0.95)));
        d = min(d, dfSegment(p, float2(0.25, 0.25), float2(0.5, 0.05)));
        d = min(d, dfSegment(p, float2(0.25, 0.95), float2(0.75, 0.95)));
    }
    else if (charID == 2) {
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.5), float2(0.2, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.8, 0.95)));
    }
    else if (charID == 3) {
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.8, 0.95)));
    }
    else if (charID == 4) {
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.95)));
    }
    else if (charID == 5) {
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.5), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.2, 0.95)));
    }
    else if (charID == 6) {
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.5), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.2, 0.95)));
    }
    else if (charID == 7) {
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.4, 0.95)));
    }
    else if (charID == 8) {
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
    }
    else if (charID == 9) {
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.2, 0.95)));
    }
    else if (charID == 10) { // 字符 P
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.5), float2(0.2, 0.5)));
    }
    else if (charID == 11) { // 字符 E
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.7, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.8, 0.95)));
    }
    else if (charID == 12) { // 字符 A
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
    }
    else if (charID == 13) { // 字符 K
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.2, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.95)));
    }
    else if (charID == 14) { // 字符 N
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.8, 0.05)));
    }
    else if (charID == 15) { // 字符 I
        d = min(d, dfSegment(p, float2(0.5, 0.05), float2(0.5, 0.95)));
        d = min(d, dfSegment(p, float2(0.25, 0.05), float2(0.75, 0.05)));
        d = min(d, dfSegment(p, float2(0.25, 0.95), float2(0.75, 0.95)));
    }
    else if (charID == 16) { // 字符 T
        d = min(d, dfSegment(p, float2(0.15, 0.05), float2(0.85, 0.05)));
        d = min(d, dfSegment(p, float2(0.5, 0.05), float2(0.5, 0.95)));
    }
    else if (charID == 17) { // 字符 S
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.5), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.2, 0.95)));
    }
    else if (charID == 18) { // :
        d = min(d, length(p - float2(0.5, 0.3)));
        d = min(d, length(p - float2(0.5, 0.7)));
    }

    return d;
}

// -----------------------------------------------------------------------------
// HDR校准
// -----------------------------------------------------------------------------
void PS_UpdateHDRCalibrationState(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    float4 previous = tex2D(SamplerHDRCalibrationStateA, float2(0.5, 0.5));
    float elapsed = previous.r + max(UI_FrameTime, 0.0) * 0.001;
    float wasEnabled = previous.g;
    float selectedColumn = previous.b;
    float selectedRow = previous.a;

    // The test patch is fixed in column 3; choose row 2, 3, or 4
    // only on the disabled -> enabled transition. Avoid an immediate repeat.
    if (UI_EnableHDRCalibration && wasEnabled < 0.5)
    {
        float randomValue = frac(sin(elapsed * 127.1 + 311.7) * 43758.5453);
        int randomIndex = min((int)floor(randomValue * 3.0), 2);

        if (selectedColumn == 2.0 && selectedRow >= 1.0 && selectedRow <= 3.0)
        {
            int previousIndex = (int)selectedRow - 1;
            if (randomIndex == previousIndex)
                randomIndex = (randomIndex + 1) % 3;
        }

        selectedColumn = 2.0;
        selectedRow = 1.0 + (float)randomIndex;
    }

    outData = float4(
        elapsed,
        UI_EnableHDRCalibration ? 1.0 : 0.0,
        selectedColumn,
        selectedRow
    );
}

void PS_CopyHDRCalibrationState(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outData : SV_Target)
{
    outData = tex2D(SamplerHDRCalibrationStateB, float2(0.5, 0.5));
}

int HDRCalibrationRoundedNits(float nits)
{
    return max((int)floor(nits + 0.5), 0);
}

int HDRCalibrationPow10(int exponent)
{
    int result = 1;
    [unroll]
    for (int i = 0; i < 6; i++)
    {
        if (i < exponent)
            result *= 10;
    }
    return result;
}

int HDRCalibrationDigitCount(int value)
{
    if (value >= 10000) return 5;
    if (value >= 1000) return 4;
    if (value >= 100) return 3;
    if (value >= 10) return 2;
    return 1;
}

int HDRCalibrationTextLength(float nits)
{
    return HDRCalibrationDigitCount(HDRCalibrationRoundedNits(nits)) + 5; // digits + space + nits
}

int HDRCalibrationTextChar(int charIndex, float nits)
{
    int value = HDRCalibrationRoundedNits(nits);
    int digitCount = HDRCalibrationDigitCount(value);

    if (charIndex < digitCount)
    {
        int divisor = HDRCalibrationPow10(digitCount - charIndex - 1);
        return (value / divisor) % 10;
    }

    int suffixIndex = charIndex - digitCount;
    if (suffixIndex == 0) return 19; // space
    if (suffixIndex == 1) return 14; // n
    if (suffixIndex == 2) return 15; // i
    if (suffixIndex == 3) return 16; // t
    return 17; // s
}

float3 BuildHDRCalibrationPatternPQ(float2 pixelPosition)
{
    // Screen is divided into 4 columns x 5 rows (20 equal cells).
    // The 5%-area test patch occupies column 3 and one of rows 2, 3, or 4.
    float patchWidth = (float)BUFFER_WIDTH / 4.0;
    float patchHeight = (float)BUFFER_HEIGHT / 5.0;

    float4 state = tex2D(SamplerHDRCalibrationStateA, float2(0.5, 0.5));
    float selectedColumn = state.b;
    float selectedRow = state.a;

    // Black PQ background.
    float3 result = 0.0;

    if (selectedColumn != 2.0 || selectedRow < 1.0 || selectedRow > 3.0)
        return result;

    float2 patchMin = float2(
        selectedColumn * patchWidth,
        selectedRow * patchHeight
    );
    float2 patchMax = patchMin + float2(patchWidth, patchHeight);

    if (pixelPosition.x < patchMin.x || pixelPosition.x >= patchMax.x ||
        pixelPosition.y < patchMin.y || pixelPosition.y >= patchMax.y)
        return result;

    // Keep the user's floating-point target luminance. Only the visible label is rounded.
    float targetNits = (float)UI_TargetPeakNits;
    float textPQ = Nits2PQ(targetNits);

    // Patch is neutral PQ white, set to a fixed PQ-code-value offset above the text.
    // Clamp at 1.0 because normalized PQ cannot represent a higher code value.
    float patchPQ = saturate(textPQ + UI_HDRCalibrationPQOffset);
    result = patchPQ;
    int textLength = HDRCalibrationTextLength(targetNits);

    // One large, horizontally centered line with comfortable margins.
    float charHeight = min(
        patchWidth * 0.80 / ((float)textLength * 0.76),
        patchHeight * 0.58
    );
    charHeight = max(charHeight, 1.0);
    float charWidth = charHeight * 0.76;
    float textWidth = charWidth * (float)textLength;

    float centerX = (patchMin.x + patchMax.x) * 0.5;
    float centerY = (patchMin.y + patchMax.y) * 0.5;
    float textOriginX = centerX - textWidth * 0.5;
    float textOriginY = centerY - charHeight * 0.5;

    if (pixelPosition.x >= textOriginX && pixelPosition.x < textOriginX + textWidth &&
        pixelPosition.y >= textOriginY && pixelPosition.y < textOriginY + charHeight)
    {
        int charIndex = (int)floor((pixelPosition.x - textOriginX) / charWidth);
        if (charIndex >= 0 && charIndex < textLength)
        {
            float localX = (pixelPosition.x - textOriginX - (float)charIndex * charWidth) / charWidth;
            float localY = (pixelPosition.y - textOriginY) / charHeight;
            int charID = HDRCalibrationTextChar(charIndex, targetNits);

            if (charID != 19) // spaces remain white
            {
                float distance = DrawVectorChar(charID, float2(localX, localY)) * charHeight;
                float strokeWidth = max(0.8, charHeight * 0.075);

                // Binary pixel coverage: no antialiasing or blending with the white patch.
                if (distance <= strokeWidth)
                    result = float3(textPQ, textPQ, textPQ);
            }
        }
    }

    return result;
}

// -----------------------------------------------------------------------------
// 映射线段可视化
// -----------------------------------------------------------------------------
float3 DrawMappingCurvePQ(float2 pixelPosition, float3 baseColor)
{
    if (!UI_ShowMappingCurve)
        return baseColor;

    float graphSize = BUFFER_WIDTH * (UI_MappingCurveSize * 0.01);
    float graphHeight = graphSize * 0.5;

    float2 graphOrigin = float2(BUFFER_WIDTH - graphSize, 0.0);
    float2 localPos = pixelPosition - graphOrigin;

    // 绘图区外立即返回，避免执行映射线段计算。
    if (localPos.x < 0.0 || localPos.x > graphSize ||
        localPos.y < 0.0 || localPos.y > graphHeight)
        return baseColor;

    float P, T, totalBudget;
    float mapping1Range, mapping1GainPercent;
    float mapping2Range, mapping2GainPercent;
    GetCurrentMappingParameters(
        P, T, totalBudget,
        mapping1Range, mapping1GainPercent,
        mapping2Range, mapping2GainPercent
    );

    float xPQ = saturate(localPos.x / graphSize);
    float yDeltaPQ = 0.5 * saturate(1.0 - localPos.y / graphHeight);

    // 横轴使用绝对 PQ 坐标；只绘制到当前平滑峰值 P，峰值右侧保持透明。
    // 白线和紧贴其下方的黑线各约 5 px，因此端点预留两条线合计的外侧宽度。
    const float halfStrokeWidth = 2.5;
    const float blackStrokeOuterWidth = halfStrokeWidth * 3.0;
    float endpointPadPQ = blackStrokeOuterWidth / graphSize;
    if (xPQ > P + endpointPadPQ)
        return baseColor;

    float samplePQ = min(xPQ, P);
    float deltaPQ = GetSegmentedPQDelta(
        samplePQ,
        P,
        T,
        totalBudget,
        mapping1Range,
        mapping1GainPercent,
        mapping2Range,
        mapping2GainPercent
    );

    // 以局部斜率将垂直偏差换算为线段法线方向的屏幕像素距离，
    // 使线宽在平缓段和陡峭段保持近似一致（约 5 px）。
    float sampleStep = max(0.5 / graphSize, 1e-5);
    float deltaBefore = GetSegmentedPQDelta(
        max(samplePQ - sampleStep, 0.0), P, T, totalBudget,
        mapping1Range, mapping1GainPercent,
        mapping2Range, mapping2GainPercent
    );
    float deltaAfter = GetSegmentedPQDelta(
        min(samplePQ + sampleStep, P), P, T, totalBudget,
        mapping1Range, mapping1GainPercent,
        mapping2Range, mapping2GainPercent
    );
    float slope = (deltaAfter - deltaBefore) /
        max(min(samplePQ + sampleStep, P) - max(samplePQ - sampleStep, 0.0), 1e-5);

    // 带符号的法线距离：正值位于曲线上方，负值位于曲线下方。
    // 字幕边界线约 5 px；映射曲线白线和下侧黑线分别采用相同宽度。
    float signedNormalDistance = (yDeltaPQ - deltaPQ) * graphSize /
         sqrt(1.0 + slope * slope);

    // 黑线紧贴白线下侧：从白线下边缘延伸约 5 px。
    float blackLineAlpha =
        smoothstep(-blackStrokeOuterWidth - 0.75,
                   -blackStrokeOuterWidth + 0.75,
                   signedNormalDistance) *
        (1.0 - smoothstep(-halfStrokeWidth - 0.75,
                          -halfStrokeWidth + 0.75,
                          signedNormalDistance));

    // 白线仍以原映射曲线为中心，宽度约 5 px。
    float whiteLineAlpha = 1.0 - smoothstep(
        halfStrokeWidth - 0.75,
        halfStrokeWidth + 0.75,
        abs(signedNormalDistance)
    );

    // 先绘制黑线，再绘制白线，形成上白下黑的相邻双线效果。
    baseColor = lerp(baseColor, float3(0.0, 0.0, 0.0), blackLineAlpha);

    if (whiteLineAlpha > 0.0)
    {
        float linePQ = Nits2PQ(UI_MappingCurveBrightnessNits);
        baseColor = lerp(baseColor, float3(linePQ, linePQ, linePQ), whiteLineAlpha);
    }

    return baseColor;
}

void PS_RenderOSD(
    in float4 pos : SV_Position,
    in float2 texcoord : TEXCOORD,
    out float4 outColor : SV_Target)
{
    float4 source = tex2D(SamplerMappedPQ, texcoord);
    float3 color = source.rgb;

    // 映射线段属于最终 OSD 叠加层；校准图案在函数末尾覆盖全部叠加内容。
    if (UI_ShowMappingCurve)
        color = DrawMappingCurvePQ(pos.xy, color);

    if (UI_ShowOSD)
    {
        float currentPeakNits = tex2D(SamplerPeakDataA, float2(0.5, 0.5)).r;
        int displayValue = clamp((int)currentPeakNits, 0, 99999);

        int strIDs[20];
        int totalChars = 0;

        strIDs[totalChars++] = 10; // P
        strIDs[totalChars++] = 11; // E
        strIDs[totalChars++] = 12; // A
        strIDs[totalChars++] = 13; // K
        strIDs[totalChars++] = 18; // :
        strIDs[totalChars++] = 19; // Space

        int digits[5];
        int valLen = 0;
        int tempVal = displayValue;

        if (tempVal == 0)
        {
            digits[0] = 0;
            valLen = 1;
        }
        else
        {
            while (tempVal > 0 && valLen < 5)
            {
                digits[valLen++] = tempVal % 10;
                tempVal /= 10;
            }
        }

        for (int d = valLen - 1; d >= 0; --d)
            strIDs[totalChars++] = digits[d];

        strIDs[totalChars++] = 19; // Space
        strIDs[totalChars++] = 14; // N
        strIDs[totalChars++] = 15; // I
        strIDs[totalChars++] = 16; // T
        strIDs[totalChars++] = 17; // S

        float scale = UI_OSDScale;
        float charW = 14.0 * scale;
        float charH = 20.0 * scale;
        float padX = 16.0 * scale;
        float padY = 12.0 * scale;
        float barH = 4.0 * scale;
        float gapY = 8.0 * scale;

        float textW = totalChars * charW;
        float panelW = textW + padX * 2.0;
        float panelH = padY * 2.0 + charH + gapY + barH;

        float2 panelOrigin = float2((float)UI_OSDPosX, (float)UI_OSDPosY);
        float2 p = pos.xy - panelOrigin;
        float2 panelCenter = float2(panelW, panelH) * 0.5;
        float dBox = sdRoundedBox(p - panelCenter, panelCenter, 6.0 * scale);

        if (dBox <= 0.0)
        {
            float alphaBg = (1.0 - smoothstep(-2.0, 0.0, dBox)) * 0.82;
            float3 bgCol = float3(0.015, 0.018, 0.025);
            color = lerp(color, bgCol, alphaBg);

            float topBorderDist = abs(p.y - 1.0)
                + max(0.0, abs(p.x - panelCenter.x) - panelCenter.x + 4.0);
            float topGlow = 1.0 - smoothstep(0.0, 1.5 * scale, topBorderDist);
            float osdPQGlow = Nits2PQ(UI_OSDBrightnessNits * 1.5);
            color += float3(0.2, 0.5, 0.9) * osdPQGlow * topGlow * 0.6;

            float2 textP = p - float2(padX, padY);
            if (textP.x >= 0.0 && textP.x < textW &&
                textP.y >= 0.0 && textP.y < charH)
            {
                int charIdx = (int)floor(textP.x / charW);
                if (charIdx >= 0 && charIdx < totalChars)
                {
                    int cID = strIDs[charIdx];
                    if (cID != 19)
                    {
                        float localX = textP.x - ((float)charIdx * charW);
                        float2 charUV = float2(localX / charW, textP.y / charH);

                        float dist = DrawVectorChar(cID, charUV) * charH;
                        float thickness = 1.6 * scale;
                        float distShadow = DrawVectorChar(
                            cID, charUV - float2(0.04, 0.04)
                        ) * charH;

                        float shadowAlpha =
                            (1.0 - smoothstep(thickness - 1.0, thickness + 1.0, distShadow)) * 0.5;
                        color = lerp(color, float3(0.0, 0.0, 0.0), shadowAlpha);

                        float textAlpha =
                            1.0 - smoothstep(thickness - 1.2, thickness, dist);

                        if (textAlpha > 0.0)
                        {
                            float targetPQ = Nits2PQ(UI_OSDBrightnessNits);
                            float3 textCol = (charIdx >= 6 && charIdx < 6 + valLen)
                                ? float3(1.0, 0.8, 0.3) * targetPQ
                                : float3(0.85, 0.9, 0.95) * targetPQ;
                            color = lerp(color, textCol, textAlpha);
                        }
                    }
                }
            }

            float2 barP = p - float2(padX, padY + charH + gapY);
            if (barP.x >= 0.0 && barP.x < textW &&
                barP.y >= 0.0 && barP.y < barH)
            {
                float fillRatio = saturate(
                    currentPeakNits / max(UI_TargetPeakNits, 1.0)
                );
                float barFillW = textW * fillRatio;
                float barBgPQ = Nits2PQ(UI_OSDBrightnessNits * 0.15);
                color = float3(barBgPQ, barBgPQ, barBgPQ);

                if (barP.x < barFillW)
                {
                    float barFillPQ = Nits2PQ(UI_OSDBrightnessNits * 1.2);
                    float3 barCol = lerp(
                        float3(0.2, 0.7, 1.0),
                        float3(1.0, 0.6, 0.1),
                        fillRatio
                    ) * barFillPQ;
                    color = barCol;
                }
            }
        }
    }

    if (UI_SubtitleMode >= 1 && UI_ShowSubtitleBounds)
    {
        float topY = saturate(min(UI_SubtitleTop, UI_SubtitleBottom)) * BUFFER_HEIGHT;
        float bottomY = saturate(max(UI_SubtitleTop, UI_SubtitleBottom)) * BUFFER_HEIGHT;
        if (abs(pos.y - topY) <= 2.5 || abs(pos.y - bottomY) <= 2.5)
        {
            float subtitleBoundaryPQ = Nits2PQ(400.0);
            color = float3(subtitleBoundaryPQ, subtitleBoundaryPQ, subtitleBoundaryPQ);
        }
    }

    // Calibration mode replaces the complete visible image with a PQ test pattern.
    // The pattern is generated in PQ/BT.2020 and then follows the same scRGB output path.
    if (UI_EnableHDRCalibration)
        color = BuildHDRCalibrationPatternPQ(pos.xy);

    if (UI_UseScRGB)
        color = PQ2020ToScRGB(color);

    outColor = float4(color, UI_EnableHDRCalibration ? 1.0 : source.a);
}

technique HDR_PQ_Brightness_Mapping < ui_label = "HDR动态上映射"; >
{
    // -------------------------------------------------------------------------
    // HDR calibration state update
    // -------------------------------------------------------------------------
    pass Pass_HDRCalibrationStateUpdate
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_UpdateHDRCalibrationState;
        RenderTarget = TexHDRCalibrationStateB;
    }

    pass Pass_HDRCalibrationStateCopy
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_CopyHDRCalibrationState;
        RenderTarget = TexHDRCalibrationStateA;
    }

    pass Pass0_InputNormalize
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_InputToPQ;
        RenderTarget = TexWorkingPQ;
    }

    pass Pass0_SubtitleGrayScan
    {
        ComputeShader = CS_SubtitleGrayScan<8, 8>;
        DispatchSizeX = (BUFFER_WIDTH + 7) / 8;
        DispatchSizeY = (BUFFER_HEIGHT + 7) / 8;
    }

    pass Pass0_SubtitleClusterScan
    {
        ComputeShader = CS_SubtitleClusterScan<8, 8>;
        DispatchSizeX = (BUFFER_WIDTH + 7) / 8;
        DispatchSizeY = (BUFFER_HEIGHT + 7) / 8;
    }

    pass Pass0_SubtitleStatsReset
    {
        ComputeShader = CS_ResetSubtitleStats<8, 8>;
        DispatchSizeX = (BUFFER_WIDTH + 7) / 8;
        DispatchSizeY = 1;
    }

    pass Pass0_Subtitle3x3Scan
    {
        ComputeShader = CS_Subtitle3x3Scan<8, 8>;
        DispatchSizeX = (BUFFER_WIDTH + 7) / 8;
        DispatchSizeY = (BUFFER_HEIGHT + 7) / 8;
    }

    pass Pass0_SubtitleGate
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_SubtitleGate;
        RenderTarget = TexSubtitleGate;
    }

    pass Pass0_Subtitle5x5Scan
    {
        ComputeShader = CS_Subtitle5x5Scan<8, 8>;
        DispatchSizeX = (BUFFER_WIDTH + 7) / 8;
        DispatchSizeY = (BUFFER_HEIGHT + 7) / 8;
    }

    pass Pass0_SubtitleResolve
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_SubtitleResolve;
        RenderTarget = TexSubtitleExtentB;
    }

    pass Pass0_SubtitleUpdateLock
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_UpdateSubtitleLock;
        RenderTarget = TexSubtitleExtentNext;
    }

    pass Pass0_SubtitleCopyLock
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_CopySubtitleExtent;
        RenderTarget = TexSubtitleExtentA;
    }

    pass Pass1_ResetPeak
    {
        ComputeShader = CS_ResetPeak<1, 1>;
        DispatchSizeX = 1;
        DispatchSizeY = 1;
    }

    pass Pass1_ScanPeak
    {
        ComputeShader = CS_ScanPeak<8, 8>;
        DispatchSizeX = (BUFFER_WIDTH + 7) / 8;
        DispatchSizeY = (BUFFER_HEIGHT + 7) / 8;
    }

    pass Pass2_AnalyzePeak
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_AnalyzePeak;
        RenderTarget = TexPeakDataB;
    }

    pass Pass2_CopyPeakData
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_CopyPeakData;
        RenderTarget = TexPeakDataA;
    }

    pass Pass3_PQBrightnessMap
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_PQBrightnessMap;
        RenderTarget = TexMappedPQ;
    }

    pass Pass4_RenderOSD
    {
        VertexShader = PostProcessVS;
        PixelShader = PS_RenderOSD;
    }
}
