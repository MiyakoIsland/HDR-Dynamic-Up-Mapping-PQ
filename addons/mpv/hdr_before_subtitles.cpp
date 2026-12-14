// Optional ReShade add-on for mpv's gpu-next D3D11 renderer.
#include <reshade.hpp>
#include <d3d11_1.h>
#include <wrl/client.h>
#include <cstring>
#include <cwchar>

using Microsoft::WRL::ComPtr;
namespace api = reshade::api;

namespace {
struct __declspec(uuid("CB14F5A3-137E-4E3E-AB10-3D2A6D844097")) Output {
    api::swapchain *chain = nullptr;
    api::effect_runtime *runtime = nullptr;
    ComPtr<ID3D11DeviceContext1> context;
    ComPtr<ID3DDeviceContextState> effects;
    bool checked = false;
    bool reported = false;
};

bool is_mpv()
{
    wchar_t path[MAX_PATH];
    const DWORD length = GetModuleFileNameW(nullptr, path, MAX_PATH);
    if (!length || length >= MAX_PATH)
        return false;
    const auto *name = std::wcsrchr(path, L'\\');
    return name && _wcsicmp(name + 1, L"mpv.exe") == 0;
}

void init_swapchain(api::swapchain *chain, bool)
{
    if (chain->get_device()->get_api() != api::device_api::d3d11)
        return;

    auto *back = reinterpret_cast<ID3D11Texture2D *>(chain->get_current_back_buffer().handle);
    if (!back)
        return;
    D3D11_TEXTURE2D_DESC desc;
    back->GetDesc(&desc);
    if (desc.Format != DXGI_FORMAT_R10G10B10A2_UNORM && desc.Format != DXGI_FORMAT_R10G10B10A2_TYPELESS)
        return;

    // D3D11 exposes buffer zero throughout presentation. Tag only this texture
    // so an intermediate surface of the same size cannot trigger the effect.
    auto *out = chain->create_private_data<Output>();
    out->chain = chain;
    if (FAILED(back->SetPrivateData(__uuidof(Output), sizeof(out), &out)))
        chain->destroy_private_data<Output>();
}

void destroy_swapchain(api::swapchain *chain, bool)
{
    if (!chain->get_private_data<Output>())
        return;
    if (auto *back = reinterpret_cast<ID3D11Texture2D *>(chain->get_current_back_buffer().handle))
        back->SetPrivateData(__uuidof(Output), 0, nullptr);
    chain->destroy_private_data<Output>();
}

void init_runtime(api::effect_runtime *runtime)
{
    // ReShade's D3D11 runtime shares private data with its swap chain.
    auto *out = runtime->get_private_data<Output>();
    if (!out)
        return;
    auto *device = reinterpret_cast<ID3D11Device *>(runtime->get_device()->get_native());
    ComPtr<ID3D11Device1> device1;
    if (FAILED(device->QueryInterface(IID_PPV_ARGS(&device1))))
        return;
    const auto level = device->GetFeatureLevel();
    const UINT flags = (device->GetCreationFlags() & D3D11_CREATE_DEVICE_SINGLETHREADED)
        ? D3D11_1_CREATE_DEVICE_CONTEXT_STATE_SINGLETHREADED : 0;
    if (FAILED(device1->CreateDeviceContextState(flags, &level, 1, D3D11_SDK_VERSION,
            __uuidof(ID3D11Device1), nullptr, out->effects.ReleaseAndGetAddressOf())))
        return;
    device1->GetImmediateContext1(out->context.ReleaseAndGetAddressOf());
    out->runtime = runtime;
}

void destroy_runtime(api::effect_runtime *runtime)
{
    if (auto *out = runtime->get_private_data<Output>()) {
        out->runtime = nullptr;
        out->effects.Reset();
        out->context.Reset();
    }
}

bool active_mapper(api::effect_runtime *runtime)
{
    // render_effects moves the entire effect chain. Do not move unrelated
    // techniques, or combine pre-composition with the shader's area mask.
    if (!runtime->get_effects_state())
        return false;
    api::effect_technique mapper = {};
    unsigned active = 0;
    runtime->enumerate_techniques(nullptr, [&](api::effect_runtime *rt, api::effect_technique tech) {
        if (rt->get_technique_state(tech)) {
            mapper = tech;
            ++active;
        }
    });
    if (active != 1)
        return false;
    char name[128] = {};
    runtime->get_technique_name(mapper, name);
    if (std::strcmp(name, "HDR_PQ_Brightness_Mapping") != 0)
        return false;
    char file[MAX_PATH] = {};
    runtime->get_technique_effect_name(mapper, file);
    const auto mode = runtime->find_uniform_variable(file, "UI_SubtitleMode");
    const auto scrgb = runtime->find_uniform_variable(file, "UI_UseScRGB");
    if (!mode.handle || !scrgb.handle)
        return false;
    int32_t subtitles = -1;
    bool force_scrgb = true;
    runtime->get_uniform_value_int(mode, &subtitles, 1);
    runtime->get_uniform_value_bool(scrgb, &force_scrgb, 1);
    return subtitles == 0 && !force_scrgb;
}

bool before_draw(api::command_list *cmd, uint32_t indices, uint32_t instances,
                 uint32_t, int32_t, uint32_t)
{
    // libplacebo emits indexed, alpha-blended overlay quads (six indices each).
    if (instances != 1 || indices == 0 || indices % 6 != 0 ||
        cmd->get_device()->get_api() != api::device_api::d3d11)
        return false;
    auto *ctx = reinterpret_cast<ID3D11DeviceContext *>(cmd->get_native());
    if (ctx->GetType() != D3D11_DEVICE_CONTEXT_IMMEDIATE)
        return false;
    ComPtr<ID3D11RenderTargetView> view;
    ctx->OMGetRenderTargets(1, &view, nullptr);
    if (!view)
        return false;
    ComPtr<ID3D11Resource> target;
    view->GetResource(&target);
    Output *out = nullptr;
    UINT size = sizeof(out);
    if (FAILED(target->GetPrivateData(__uuidof(Output), &size, &out)) || !out ||
        !out->runtime || out->checked || cmd != out->runtime->get_command_queue()->get_immediate_command_list())
        return false;

    D3D11_PRIMITIVE_TOPOLOGY topology;
    ctx->IAGetPrimitiveTopology(&topology);
    ComPtr<ID3D11BlendState> blend;
    ctx->OMGetBlendState(&blend, nullptr, nullptr);
    if (topology != D3D11_PRIMITIVE_TOPOLOGY_TRIANGLELIST || !blend)
        return false;
    D3D11_BLEND_DESC desc;
    blend->GetDesc(&desc);
    const auto &rt = desc.RenderTarget[0];
    if (!rt.BlendEnable || rt.BlendOp != D3D11_BLEND_OP_ADD || rt.BlendOpAlpha != D3D11_BLEND_OP_ADD ||
        (rt.SrcBlend != D3D11_BLEND_ONE && rt.SrcBlend != D3D11_BLEND_SRC_ALPHA) ||
        rt.DestBlend != D3D11_BLEND_INV_SRC_ALPHA ||
        rt.SrcBlendAlpha != D3D11_BLEND_ONE || rt.DestBlendAlpha != D3D11_BLEND_INV_SRC_ALPHA)
        return false;

    out->checked = true;
    if (out->chain->get_color_space() != api::color_space::hdr10_pq || !active_mapper(out->runtime))
        return false;

    // Run once on the video, then restore mpv's complete pipeline before it
    // draws the first overlay. RGB10A2 has no separate sRGB view.
    ComPtr<ID3DDeviceContextState> saved;
    out->context->SwapDeviceContextState(out->effects.Get(), &saved);
    const api::resource_view rtv{reinterpret_cast<uintptr_t>(view.Get())};
    out->runtime->render_effects(cmd, rtv, rtv);
    out->context->SwapDeviceContextState(saved.Get(), nullptr);
    if (!out->reported) {
        reshade::log::message(reshade::log::level::info, "Rendered HDR mapping before mpv subtitles/OSD.");
        out->reported = true;
    }
    return false; // Always let mpv submit the original draw.
}

void end_frame(api::effect_runtime *runtime)
{
    if (auto *out = runtime->get_private_data<Output>())
        out->checked = false;
}
} // namespace

extern "C" __declspec(dllexport) const char *NAME = "mpv HDR before subtitles";
extern "C" __declspec(dllexport) const char *DESCRIPTION = "Run HDR Dynamic Up-Mapping before mpv draws subtitles and OSD.";

BOOL APIENTRY DllMain(HMODULE module, DWORD reason, LPVOID)
{
    using reshade::addon_event;
    if (reason == DLL_PROCESS_ATTACH) {
        if (!reshade::register_addon(module))
            return FALSE;
        if (!is_mpv())
            return TRUE;
        reshade::register_event<addon_event::init_swapchain>(init_swapchain);
        reshade::register_event<addon_event::destroy_swapchain>(destroy_swapchain);
        reshade::register_event<addon_event::init_effect_runtime>(init_runtime);
        reshade::register_event<addon_event::destroy_effect_runtime>(destroy_runtime);
        reshade::register_event<addon_event::draw_indexed>(before_draw);
        reshade::register_event<addon_event::reshade_present>(end_frame);
    } else if (reason == DLL_PROCESS_DETACH) {
        reshade::unregister_addon(module);
    }
    return TRUE;
}
