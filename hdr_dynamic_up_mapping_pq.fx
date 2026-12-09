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
    ui_label = "Target Peak Luminance";
    ui_tooltip = "Set this to the peak luminance measured via HDR calibration in the current display mode,\nand disable tone mapping in Windows, mpv, and your display as much as possible.\nFor example, set Windows and mpv peak luminance to 10000 nits or the highest available value (to disable mapping),\nand select HGIG or a similar mode on your display that disables HDR tone mapping.\n\nIf you are unfamiliar with your display,\nchoose the darkest mode used in daily viewing and enter the peak luminance measured during HDR calibration here.\nThe darkest daily mode usually has weaker display tone mapping and tracks the reference PQ curve more closely.\n\nFor PC games, setting the in-game (or RenoDX) peak luminance to 1000 nits is recommended.\nIf your display's peak luminance is below 1000 nits, match the actual display peak instead\n(for example, 800 nits in-game/RenoDX for an 800-nit display).\n\nIf you are already satisfied with a PC game's native HDR tone mapping,\nyou can also set the in-game (or RenoDX) peak luminance to match your display's peak luminance\n(for example, 2000 nits in-game/RenoDX for a 2000-nit display).\nIn that case, the shader acts as real-time highlight compensation rather than full upward mapping.";
> = 2800.0;

uniform bool UI_EnableHDRCalibration <
    ui_label = "HDR Calibration";
    ui_tooltip = "Temporarily replaces the normal image with an HDR calibration pattern while enabled; restores normal view when disabled.\n\nWhile enabled, adjust \"Target Peak Luminance\" slightly—the same luminance value is shown inside the white rectangle on the right\nuntil the number on the right can no longer be distinguished by the human eye.\n\nFor example, if \"Target Peak Luminance\" is set to 550 nits, \"550 nits\" is still readable on the right.\nWhen you raise \"Target Peak Luminance\" to 551 nits and the digits on the right become unreadable, calibration is complete at that point.\nIf you prefer a rounded integer, you can also add roughly 50 nits on top of the calibrated value.";
> = false;

uniform float UI_AverageBrightness <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 100.0; ui_step = 1.0;
    ui_label = "Viewing Environment Brightness";
    ui_tooltip = "Keeps highlights intact while adjusting mapping strength in non-highlight regions to suit different viewing environments.\n\nDark room recommended: 0–49\nLowering this reduces non-highlight mapping strength, increasing contrast between non-highlights and highlights.\nLowering it further may cause banding or clipping in highlights; if so, lower \"Mapping Strength Limit\".\nAt 0, non-highlight regions remain at source levels and only highlights are mapped upward.\n35 is the default for the v1.0.0 Dark Room preset.\n\nBright room recommended: 50–100\nRaising this improves shadow detail visibility in brighter rooms.\n50 is the default for the v1.0.0 Bright Room preset.\n\nWhen \"Show Mapping Line\" under \"More Options\" is checked, the mapping line state is shown live in the top-right corner.\n\n\n\nDetails:\n\n0–49 maps to the four \"Custom 3-Segment Mapping Line\" parameters under \"More Options\":\nSegment 1 end X: 0.9\nSegment 1 end Y: 0–49\nSegment 2 end X: 0.5\nSegment 2 end Y: 50\n\n50–100 maps to the four \"Custom 3-Segment Mapping Line\" parameters under \"More Options\":\nSegment 1 end X: 0.3\nSegment 1 end Y: 50–100\nSegment 2 end X: 0.5\nSegment 2 end Y: 50\n\n\"Viewing Environment Brightness\" has no effect while \"Custom 3-Segment Mapping Line\" is checked.";
> = 35.0;

uniform int UI_PeakDetectionMode <
    ui_type = "combo";
    ui_label = "Peak Detection Mode";
    ui_items =
        "1: Brightest Pixel (Most Natural)\0"
        "2: Brightest Pixel + 3x3 Median (Best for Movies & TV)\0"
        "3: 160x90 Sample Points + 3x3 Median (Best for Games & General)\0"
        "4: 32x32 Sample Points + 5x5 Median (Most Vivid)\0";
    ui_tooltip = "It's recommended to start with Mode 4. Generally speaking, the lower the mode number, the lower the mapped brightness, but it looks more natural.\nMode 1 was used by the v1.0.0 \"Dark Room - Movies\" preset.\nMode 4 was used by the v1.0.0 \"Dark Room - Games & General\" and \"Bright Room - General\" presets.\n\nWhen \"OSD: Show Raw Peak\" under \"More Options\" is checked, the detected peak luminance is displayed in the top-left corner.\n\n\n\nDetails:\n\nThis setting controls how source peak luminance is detected, and different modes yield different values.\nThe shader maps the detected peak toward \"Target Peak Luminance\", which means:\n\nMode 1:\nUses the single brightest pixel in the frame as the peak.\nProduces the most natural look and best tonal separation,\nbut many HDR sources get their peak from just a single pixel while real highlight areas have lower luminance,\nso the mapped image can still look flat.\nChoose this mode if display peak is much higher than content peak and you want the most natural result.\n\nMode 2:\nSimilar to Mode 1, but adds a 3x3 median filter to suppress isolated 1–4 pixel specular spikes.\nA middle ground that keeps the image natural while reducing single-pixel highlight interference.\n\nMode 3:\nSamples 160x90 = 14,400 points across the frame and applies a 3x3 median filter.\nHas a small chance of missing tiny isolated highlights (which are also less noticeable to the eye),\nusing more perceptible highlights as the mapping reference so the image looks livelier.\nThe trade-off is that missed tiny highlights may be mapped higher, potentially clipping subtle detail.\n\nMode 4:\nMost vivid mode.\nIf a mapped image still looks dim because source highlights only occupy a few pixels, try switching to this mode.";
> = 3;
// Combo indices are zero-based: 0 = Mode 1, 1 = Mode 2, 2 = Mode 3, 3 = Mode 4.

uniform float UI_MappingStrengthLimit <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 50.0; ui_step = 1.0;
    ui_label = "Mapping Strength Limit";
    ui_tooltip = "Lower values look more natural and stay closer to the source.\nHigher values look more vivid, but may distort some highlights.\n\nEach +1 increases the allowed maximum mapping delta cap by 0.01 PQ.\nIf a mapped image still looks dim because the source is too dark, increase this value until satisfied.";
> = 20.0;

uniform float UI_ColorExpansionStrength <
    ui_type = "slider";
    ui_min = 0.0; ui_max = 50.0; ui_step = 1.0;
    ui_label = "Highlight Color Expansion";
    ui_tooltip = "Brighter pixels receive stronger color expansion.\nRecommended: 0–20 (matches v1.0.0 recommended 0–4 with identical effect).\nOff: 0.";
> = 0.0;

uniform bool UI_ShowOSD <
    ui_category = "More Options";
    ui_category_closed = true;
    ui_label = "OSD: Show Raw Peak";
    ui_tooltip = "Displays the detected peak luminance of the source image.\nThe value depends on the selected detection mode and updates every 500 ms.";
> = false;

uniform float UI_OSDBrightnessNits <
    ui_category = "More Options";
    ui_type = "slider";
    ui_min = 10.0; ui_max = 500.0; ui_step = 5.0;
    ui_label = "OSD Text Luminance";
    ui_tooltip = "Unit: nits.";
> = 50.0;

uniform float UI_OSDScale <
    ui_category = "More Options";
    ui_type = "slider";
    ui_min = 0.5; ui_max = 10.0; ui_step = 0.1;
    ui_label = "OSD Scale";
> = 2.0;

uniform int UI_OSDPosX <
    ui_category = "More Options";
    ui_type = "slider";
    ui_min = 0; ui_max = 3840; ui_step = 5;
    ui_label = "OSD Position X";
> = 10;

uniform int UI_OSDPosY <
    ui_category = "More Options";
    ui_type = "slider";
    ui_min = 0; ui_max = 2160; ui_step = 5;
    ui_label = "OSD Position Y";
> = 10;

uniform bool UI_UseScRGB <
    ui_category = "More Options";
    ui_label = "Force scRGB";
    ui_tooltip = "Enable for the few HDR games that use a global scRGB color space\nso mapping behaves normally when checked.";
> = false;

uniform int UI_SubtitleMode <
    ui_category = "More Options";
    ui_type = "combo";
    ui_label = "Disable Subtitle Mapping";
    ui_items =
        "Disabled\0"
        "Disable Subtitle Mapping (Black Box, White Text)\0"
        "Disable Subtitle Mapping (Black Box, White Text) + Dim Subtitle Area to 50%\0"
        "Disable Subtitle Mapping (Black Box, White Text) + Dim Subtitle Area to 25%\0";
    ui_tooltip = "Define the subtitle detection band using \"Subtitle Top Boundary\" and \"Subtitle Bottom Boundary\" below.\nWhen subtitles are detected, mapping is disabled in the subtitle area so it keeps its original luminance.\nYou can also optionally reduce luminance in the subtitle area to 50% or 25% while mapping is disabled.";
> = 0;

uniform bool UI_ShowSubtitleBounds <
    ui_category = "More Options";
    ui_label = "Disable Subtitle Mapping: Show Boundaries";
    ui_tooltip = "Shows top and bottom guide lines for the subtitle detection area to aid adjustment.";
> = false;

uniform float UI_SubtitleTop <
    ui_category = "More Options";
    ui_type = "slider"; ui_min = 0.0; ui_max = 1.0; ui_step = 0.001;
    ui_label = "Subtitle Top Boundary";
> = 0.759;

uniform float UI_SubtitleBottom <
    ui_category = "More Options";
    ui_type = "slider"; ui_min = 0.0; ui_max = 1.0; ui_step = 0.001;
    ui_label = "Subtitle Bottom Boundary";
> = 0.810;

uniform bool UI_ShowMappingCurve <
    ui_category = "More Options";
    ui_label = "Show Mapping Line";
    ui_tooltip = "Displays the current 3-segment mapping line live in the top-right corner (the three segments may form a single straight line or two straight-line segments).\nX axis: 0–1 PQ, representing source PQ code value range.\nY axis: 0–0.5 PQ, representing mapping delta (not the mapped PQ value).\nNo axes, grid, or ticks are drawn—only the live 3-segment mapping line.\nThe plot area is a 2:1 rectangle anchored flush against the top-right corner of the screen.\nThe rightmost endpoint corresponds to the source peak luminance (in PQ) after peak detection and temporal smoothing.";
> = false;

uniform float UI_MappingCurveSize <
    ui_category = "More Options";
    ui_type = "slider";
    ui_min = 5.0; ui_max = 40.0; ui_step = 1.0;
    ui_label = "Mapping Line Size";
    ui_tooltip = "Plot area width as a percentage of screen width.";
> = 30.0;

uniform float UI_MappingCurveBrightnessNits <
    ui_category = "More Options";
    ui_type = "slider";
    ui_min = 5.0; ui_max = 500.0; ui_step = 5.0;
    ui_label = "Mapping Line Luminance";
    ui_tooltip = "Unit: nits.";
> = 300.0;

uniform bool UI_EngineeringMode <
    ui_category = "More Options";
    ui_label = "Custom 3-Segment Mapping Line";
    ui_tooltip = "When checked, adjust mapping using the four parameters below.\nUncheck to return to \"Viewing Environment Brightness\" above.\n\nBoth axes of the mapping line use a 0–1 PQ coordinate range; all mapping-delta calculations are performed in this coordinate space, not in actual luminance units.\n\nEach segment uses \"linear delta growth\" between its start and end:\nmapping delta increases linearly with source PQ—equal source PQ steps (X) produce equal delta steps (Y).\nExample: at 0 PQ source, delta is 0 (pure black unchanged); at 0.5 PQ source, delta is 0.3 (~92 nits mapped to ~1551 nits).\nBetween 0 and 0.5 PQ, every +0.1 source PQ adds +0.06 delta (from which each pixel's mapped output luminance is computed).\nThus, each segment appears as a straight line in PQ delta space.\n\nThe four parameters define Segment 1 and Segment 2; Segment 3 is automatically computed from the remaining budget.";
> = false;

uniform float UI_Mapping1Range <
    ui_category = "More Options";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
    ui_label = "Segment 1 End X Position";
    ui_tooltip ="Sets the relative X position of Segment 1's end (0–1 across the source range from black to peak).\nSegment 1 starts at 0 PQ (pure black).";
> = 0.5;

uniform float UI_Mapping1GainPercent <
    ui_category = "More Options";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 100.0; ui_step = 1.0;
    ui_label = "Segment 1 End Y Position";
    ui_tooltip = "Sets the relative Y position of Segment 1's end (0–100 from 0 delta to max delta).\n0 means 0 delta at the end, keeping the entire first segment unchanged.\n50 means the end delta matches full-range linear delta growth.\n100 means the end delta equals Target Peak Luminance minus source peak (maximum available mapping budget).";
> = 50.0;

uniform float UI_Mapping2Range <
    ui_category = "More Options";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 1.0; ui_step = 0.01;
    ui_label = "Segment 2 End X Position";
    ui_tooltip ="Sets the relative X position of Segment 2's end (0–1 across the remaining source range from Segment 1's end to peak).\nSegment 2 starts where Segment 1 ends.";
> = 0.5;

uniform float UI_Mapping2GainPercent <
    ui_category = "More Options";
    ui_type = "drag";
    ui_min = 0.0; ui_max = 100.0; ui_step = 1.0;
    ui_label = "Segment 2 End Y Position";
    ui_tooltip = "Sets the relative Y position of Segment 2's end (0–100 from Segment 1's end delta to max delta).\n0 means the end delta equals Segment 1's end delta, holding delta flat across Segment 2.\n50 means the end delta matches linear delta growth across the range after Segment 1.\n100 means the end delta equals Target Peak Luminance minus source peak (maximum available mapping budget).";
> = 50.0;

uniform float UI_FrameTime < source = "frametime"; >;

#define PEAK_REFRESH_MS 500.0
#define PEAK_MAPPING_FLOOR_PQ 0.5
#define UI_AdaptationSpeedFall 0.3
#define UI_AdaptationSpeedRise 1.0
#define UI_HDRCalibrationPQOffset 0.010

// -----------------------------------------------------------------------------
// Subtitle Detection Parameters
// -----------------------------------------------------------------------------
// Left boundary of the subtitle detection area; the right boundary is mirrored automatically (1.0 - left boundary).
#define SUBTITLE_LEFT_BOUNDARY                 0.01

// Grayscale preselection: maximum allowed difference between the highest and lowest RGB channel values.
// Clustering checks a 13x13 area around the center pixel (6 pixels in each direction) and requires at least 3 neighboring candidates.
#define SUBTITLE_GRAY_MAX_CHANNEL_DIFF         0.009

// Maximum luminance sum for a dark pixel (sum of the three RGB channels).
#define SUBTITLE_DARK_RGB_SUM_MAX              0.009

// Minimum luminance sum for a bright neighbor (sum of the three RGB channels).
#define SUBTITLE_BRIGHT_RGB_SUM_MIN             1.0

// Minimum number of clustered grayscale pixels in the two central square cells.
#define SUBTITLE_MIN_3X3_POINTS_PER_CENTER_TILE 10u

// Minimum number of samples per cell required for dark-pixel validation.
#define SUBTITLE_MIN_5X5_SAMPLE_COUNT           1u

// Minimum dark-pixel validation pass ratio for each cell.
// Dark-pixel validation checks a 7x7 neighborhood (3 pixels in each direction); bright neighbors must also satisfy the grayscale clustering condition.
#define SUBTITLE_5X5_PASS_RATIO                 0.01

// -----------------------------------------------------------------------------
// Resources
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

// PQ/BT.2020 image after HDR luminance mapping, used for final OSD composition.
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

// R = raw peak luminance (nits); G = temporally smoothed peak luminance (nits);
// B = milliseconds elapsed since the previous detection; A = initialization flag.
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

// Subtitle grayscale preselection result: one uint flag per source pixel.
texture TexSubtitleGrayMask
{
    Width = BUFFER_WIDTH;
    Height = BUFFER_HEIGHT;
    Format = R32U;
};
sampler2D<uint> SamplerSubtitleGrayMask { Texture = TexSubtitleGrayMask; };
storage2D<uint> StorageSubtitleGrayMask { Texture = TexSubtitleGrayMask; };

// 13x13 neighborhood-clustering result for each source pixel; reused by later stages to avoid rescanning neighborhoods.
texture TexSubtitleClusterMask
{
    Width = BUFFER_WIDTH;
    Height = BUFFER_HEIGHT;
    Format = R32U;
};
sampler2D<uint> SamplerSubtitleClusterMask { Texture = TexSubtitleClusterMask; };
storage2D<uint> StorageSubtitleClusterMask { Texture = TexSubtitleClusterMask; };

// For each square cell: clustered grayscale-pixel count, dark-pixel sample count, and validated-pixel count.
// Cells are ordered left 0, right 0, left 1, right 1, and so on.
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

// R = whether the central activation gate passed; G = number of complete cells on each side.
texture TexSubtitleGate
{
    Width = 1;
    Height = 1;
    Format = RGBA32F;
};
sampler2D<float4> SamplerSubtitleGate { Texture = TexSubtitleGate; };

// Subtitle mask extent-lock state:
// TexSubtitleExtentA = extent active in the previous frame (R = left, G = right, B = 0 inactive / 1 locked / 2 retained for the one-frame disappearance tail).
// TexSubtitleExtentB = raw extent detected in the current frame (R = left, G = right, B = whether subtitles are present in the current frame).
// TexSubtitleExtentNext = updated active extent for this frame (separate resource for read/write isolation).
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
// Subtitle detection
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

// Returns the cell containing a pixel. side = 0 for left, 1 for right; distance = cell index moving outward from the center.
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

    // If both complete central squares cannot fit, the entire subtitle-detection pass is invalidated.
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

// Exclude the subtitle detection area from peak detection.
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

    // Also calculate pixels around the detection rectangle for edge-clustering statistics.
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

// 13x13 neighborhood clustering: the center pixel must be a grayscale candidate, with at least 3 additional grayscale candidates nearby.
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

// Dark-pixel validation scans a 7x7 neighborhood; candidate bright neighbors must also pass the 13x13 grayscale-clustering cache.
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
    // 7x7 neighborhood, excluding the center pixel.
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

// Calculate the raw subtitle-presence decision and extent for the current frame; the lock state is advanced by PS_UpdateSubtitleLock.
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

    // If both central-cell validations fail, the current frame is classified as having no subtitles.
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

    // B = 1 indicates that subtitles were detected in the current frame.
    outData = float4((float)leftExtent, (float)rightExtent, 1.0, 0.0);
}

// Maintain the subtitle mask extent across frames:
// - Subtitles are present: if the previous frame was continuously locked (prev.b == 1.0), keep its extent; otherwise use the new extent from this frame. Set the state to 1.0.
// - No subtitles are present: if the previous frame was continuously locked (prev.b == 1.0), keep the previous extent for one additional frame while treating this frame as subtitle-free. Set the state to 2.0;
//   If the previous frame was already the disappearance tail (prev.b == 2.0) or was not locked (prev.b == 0.0), clear the mask (0, 0, 0.0).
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

    // No subtitles were detected in the current frame: retain the mask for one extra frame only when transitioning out of the locked state.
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

// Full-cell mask: apply the mask to every pixel in cells whose extent is locked or retained for the disappearance tail; otherwise, apply no mask.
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
// Peak detection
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

    // Descending partial selection sort; values[4] is the median of 9 samples.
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

    // Partial selection sort; values[12] is the median of 25 samples.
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
// Highlight color expansion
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

    // Exact inverse of the BT.2020 RGB -> LMS matrix above.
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
    // UI values 0–50 correspond to the legacy coefficient range 0–10, preserving the original strength relationship.
    float legacyStrength = UI_ColorExpansionStrength * 0.2;
    float gain = 1.0 + legacyStrength * deltaPQ * 0.5;
    ictcp.y *= gain;
    ictcp.z *= gain;

    // Clamp LMS' to the valid PQ range after the inverse transform; leave RGB unclamped for now and restore the target luminance first.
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
// Mapping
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

    // Segment 1: range [0, q1]. If the range is zero, skip the entire segment without consuming budget.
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

    // Segment 2: allocate only the budget remaining after Segment 1; skip if its range is zero.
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

    // Segment 3 exists only if a valid input interval remains after P; it consumes the remaining budget and naturally reaches the total-budget endpoint.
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
        // Beyond P, continue using the delta at the end of Segment 3; if Segment 3 does not exist, retain the endpoint delta of the last valid segment.
        delta = n3;
    }

    return max(delta, 0.0);
}

// Shared mapping-parameter interface
// The main mapping module and mapping-line visualization share the same smoothed peak, budget, and three-segment parameters.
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
        // Mode 1: disable mapping in the subtitle area only. Modes 2/3: also reduce its linear-light luminance while mapping is disabled.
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
    // The mapping budget and three-segment parameters have already been obtained through the shared interface; line visualization uses the same interface.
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
    else if (charID == 10) { // Character P
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.5)));
        d = min(d, dfSegment(p, float2(0.8, 0.5), float2(0.2, 0.5)));
    }
    else if (charID == 11) { // Character E
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.7, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.8, 0.95)));
    }
    else if (charID == 12) { // Character A
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.05)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.5)));
    }
    else if (charID == 13) { // Character K
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.2, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.05), float2(0.2, 0.5)));
        d = min(d, dfSegment(p, float2(0.2, 0.5), float2(0.8, 0.95)));
    }
    else if (charID == 14) { // Character N
        d = min(d, dfSegment(p, float2(0.2, 0.95), float2(0.2, 0.05)));
        d = min(d, dfSegment(p, float2(0.2, 0.05), float2(0.8, 0.95)));
        d = min(d, dfSegment(p, float2(0.8, 0.95), float2(0.8, 0.05)));
    }
    else if (charID == 15) { // Character I
        d = min(d, dfSegment(p, float2(0.5, 0.05), float2(0.5, 0.95)));
        d = min(d, dfSegment(p, float2(0.25, 0.05), float2(0.75, 0.05)));
        d = min(d, dfSegment(p, float2(0.25, 0.95), float2(0.75, 0.95)));
    }
    else if (charID == 16) { // Character T
        d = min(d, dfSegment(p, float2(0.15, 0.05), float2(0.85, 0.05)));
        d = min(d, dfSegment(p, float2(0.5, 0.05), float2(0.5, 0.95)));
    }
    else if (charID == 17) { // Character S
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
// HDR calibration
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
// Mapping-line visualization
// -----------------------------------------------------------------------------
float3 DrawMappingCurvePQ(float2 pixelPosition, float3 baseColor)
{
    if (!UI_ShowMappingCurve)
        return baseColor;

    float graphSize = BUFFER_WIDTH * (UI_MappingCurveSize * 0.01);
    float graphHeight = graphSize * 0.5;

    float2 graphOrigin = float2(BUFFER_WIDTH - graphSize, 0.0);
    float2 localPos = pixelPosition - graphOrigin;

    // Return immediately outside the plot area to avoid mapping-line calculations.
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

    // Use absolute PQ coordinates on the X axis; draw only up to the current smoothed peak P and leave the area to its right transparent.
    // The white line and the black line directly beneath it are each about 5 px wide, so reserve the combined outer width of both lines at the endpoint.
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

    // Convert vertical deviation into screen-space distance along the segment normal using the local slope,
    // keeping the line width approximately constant (about 5 px) on both shallow and steep segments.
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

    // Signed normal distance: positive values are above the line; negative values are below it.
    // Subtitle boundary lines are about 5 px wide; the white mapping line and the black line beneath it use the same width.
    float signedNormalDistance = (yDeltaPQ - deltaPQ) * graphSize /
         sqrt(1.0 + slope * slope);

    // The black line sits directly below the white line and extends about 5 px from the white line’s lower edge.
    float blackLineAlpha =
        smoothstep(-blackStrokeOuterWidth - 0.75,
                   -blackStrokeOuterWidth + 0.75,
                   signedNormalDistance) *
        (1.0 - smoothstep(-halfStrokeWidth - 0.75,
                          -halfStrokeWidth + 0.75,
                          signedNormalDistance));

    // The white line remains centered on the original mapping line and is about 5 px wide.
    float whiteLineAlpha = 1.0 - smoothstep(
        halfStrokeWidth - 0.75,
        halfStrokeWidth + 0.75,
        abs(signedNormalDistance)
    );

    // Draw the black line first, then the white line, creating adjacent white-over-black strokes.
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

    // The mapping line is part of the final OSD overlay; the calibration pattern at the end of the function covers all overlay content.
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

technique HDR_PQ_Brightness_Mapping < ui_label = "HDR Dynamic Up-Mapping (PQ)"; >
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
