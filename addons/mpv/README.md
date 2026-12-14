# Map HDR before mpv draws subtitles

[中文说明](#中文说明)

This optional ReShade add-on lets mpv draw selectable subtitles and the on-screen display **after** HDR Dynamic Up-Mapping. The shader sees the video alone, so a subtitle can change color or position without changing the mapping between letters. Burned-in text remains part of the video.

## Build

Use Windows x64, CMake 3.21 or newer, Visual Studio with Desktop development with C++ and the Windows SDK, and the [ReShade headers](https://github.com/crosire/reshade/tree/dc744a0c73d8a0b98e99e88199b9b341f0830833/include) (tested with API 21). From the repository root, point `RESHADE_INCLUDE_DIR` at the directory containing `reshade.hpp`.

```powershell
cmake -S addons/mpv -B build/mpv -A x64 -DRESHADE_INCLUDE_DIR="C:/src/reshade/include"
cmake --build build/mpv --config Release
```

## Use

1. Install [ReShade with full add-on support](https://reshade.me/) for `mpv.exe` and install either language version of the [shader](../../README.md). Copy `build/mpv/Release/MpvHdrBeforeSubtitles.addon64` next to `mpv.exe` and ReShade's `d3d11.dll`.
2. Enable Windows HDR and use mpv's 10-bit PQ output. The following settings in `mpv.conf` keep subtitles separate from the video.

   ```ini
   vo=gpu-next
   gpu-api=d3d11
   gpu-context=d3d11
   target-colorspace-hint=auto
   blend-subtitles=no
   ```

3. In ReShade, enable only **HDR Dynamic Up-Mapping (PQ)**. Leave **Performance Mode** off so the add-on can read the shader settings. Under **More Options**, leave **Disable Subtitle Mapping** set to **Disabled** and **Force scRGB** off.
4. Play a PQ video with subtitles. Look for `Rendered HDR mapping before mpv subtitles/OSD.` in `ReShade.log` on the first matching draw. On a still frame with a nonblack background, toggle the subtitle track and check the gaps between letters. Switch the effect off and on to compare the text and the highlights.

Remove the `.addon64` file with the player closed to revert. The add-on never edits your preset.

## How it works and when it applies

The add-on recognizes the first indexed, alpha-blended overlay quads on mpv's RGB10A2 back buffer. It saves the D3D11 context state, calls ReShade's `render_effects`, restores the state and lets mpv submit the pending draw. ReShade skips its second effect pass for that frame. With no matching draw, normal presentation handles the frame.

This depends on the draw pattern used by gpu-next/libplacebo. It was tested with ReShade 6.9.0 and mpv `v0.42.0-dev-g41868e175` on D3D11. Check the log again after changing renderer versions. The add-on checks the output color space, not the source video. It leaves shader activation under your control. If another technique is active, the regional mask is enabled, or the required uniforms are unavailable, ReShade keeps its usual rendering order.

## 中文说明

这个可选插件在 mpv 叠加可切换字幕和屏显之前运行 HDR 映射。彩色 ASS、顶部字幕和 PGS 位图字幕都无需框选区域，字间背景仍按原曲线映射。硬字幕已经写进画面，会随画面一起处理。

1. 使用 Windows x64、Visual Studio 的 C++ 桌面开发组件、Windows SDK、CMake 3.21 或更高版本和上方链接的 ReShade 头文件。按 [Build](#build) 中的命令编译，替换为本机的头文件目录。
2. 为 `mpv.exe` 安装支持完整插件的 ReShade 和中英文任一版着色器。把编译出的 `MpvHdrBeforeSubtitles.addon64` 放到 `mpv.exe` 和 `d3d11.dll` 所在目录。开启 Windows HDR，按 [Use](#use) 中的配置使用 D3D11、10 位 PQ 输出和独立字幕合成。
3. 仅勾选「HDR动态上映射」，关闭 ReShade 性能模式。「更多选项」里的「关闭字幕映射」选「不启用」，「强制scRGB」保持关闭。插件根据输出色彩空间判断能否调整绘制顺序，曲线开关由用户控制。
4. 播放带字幕的 PQ 视频，在 `ReShade.log` 中查找 `Rendered HDR mapping before mpv subtitles/OSD.`。暂停在有背景的字幕帧，开关字幕对比字间背景，再开关效果对比文字和高光。

插件依赖 gpu-next 的绘制方式。更换 mpv 或渲染器版本后请复核日志。未识别到字幕或屏显绘制、同时开启其他效果、启用区域检测或无法读取参数时，沿用 ReShade 默认绘制顺序。退出播放器后移除插件文件即可恢复。
