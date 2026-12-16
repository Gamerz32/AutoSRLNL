// probe_srext.cpp — Diagnostic tool for AutoSRLNL
// Enumerates NPU adapters via DXCore and probes SuperResExt.dll variant initialization.

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <initguid.h>
#include <dxcore.h>
#include <dxcore_interface.h>
#include <d3d12.h>
#include <dxgi1_6.h>
#include <wrl/client.h>
#include <cstdio>
#include <cstdint>
#include <string>
#include <chrono>

#pragma comment(lib, "dxcore.lib")
#pragma comment(lib, "d3d12.lib")
#pragma comment(lib, "dxgi.lib")

using Microsoft::WRL::ComPtr;

typedef void(__cdecl* PFN_DSRExGetProperties)(uint32_t* outProps);
typedef HRESULT(__cdecl* PFN_DSRExGetVersionedFunctionTable)(uint32_t version, void* outTable, uint32_t tableSize);

static void list_npu_adapters() {
    ComPtr<IDXCoreAdapterFactory> factory;
    HRESULT hr = DXCoreCreateAdapterFactory(IID_PPV_ARGS(&factory));
    if (FAILED(hr)) {
        std::printf("[DXCore] DXCoreCreateAdapterFactory failed: 0x%08X\n", static_cast<unsigned>(hr));
        return;
    }

    const GUID attrs[] = { DXCORE_ADAPTER_ATTRIBUTE_D3D12_GENERIC_ML };
    ComPtr<IDXCoreAdapterList> list;
    hr = factory->CreateAdapterList(1, attrs, IID_PPV_ARGS(&list));
    if (FAILED(hr)) {
        // Fallback to core compute
        const GUID attrs2[] = { DXCORE_ADAPTER_ATTRIBUTE_D3D12_CORE_COMPUTE };
        hr = factory->CreateAdapterList(1, attrs2, IID_PPV_ARGS(&list));
    }
    if (FAILED(hr)) {
        std::printf("[DXCore] CreateAdapterList failed: 0x%08X\n", static_cast<unsigned>(hr));
        return;
    }

    uint32_t count = list->GetAdapterCount();
    std::printf("[DXCore] Found %u ML/Compute adapter(s):\n", count);
    for (uint32_t i = 0; i < count; ++i) {
        ComPtr<IDXCoreAdapter> adapter;
        if (FAILED(list->GetAdapter(i, IID_PPV_ARGS(&adapter)))) continue;

        DXCoreHardwareID hwId{};
        adapter->GetProperty(DXCoreAdapterProperty::HardwareID, &hwId);

        char desc[256] = {};
        size_t descSize = 0;
        if (SUCCEEDED(adapter->GetPropertySize(DXCoreAdapterProperty::DriverDescription, &descSize)) && descSize < sizeof(desc)) {
            adapter->GetProperty(DXCoreAdapterProperty::DriverDescription, descSize, desc);
        }

        bool isHardware = false;
        adapter->GetProperty(DXCoreAdapterProperty::IsHardware, &isHardware);

        std::printf("  [%u] %s (VEN=0x%04X, DEV=0x%04X, REV=0x%02X, HW=%d)\n",
                    i, desc, hwId.vendorID, hwId.deviceID, hwId.revision, isHardware ? 1 : 0);
        if (hwId.vendorID == 0x8086 && hwId.deviceID == 0x643E) {
            std::printf("      -> Detected Intel Core Ultra Series 2 (Lunar Lake) NPU 4000!\n");
        } else if (hwId.vendorID == 0x8086 && hwId.deviceID == 0xB03E) {
            std::printf("      -> Detected Intel Core Ultra Series 3 (Panther Lake) NPU 5000!\n");
        }
    }
}

int wmain(int argc, wchar_t** argv) {
    std::printf("=== AutoSRLNL Hardware & SuperResExt Probe ===\n");
    list_npu_adapters();

    // Check SRExtConfig in registry
    DWORD cfgVal = 0;
    DWORD cfgSize = sizeof(cfgVal);
    LSTATUS st = RegGetValueW(
        HKEY_CURRENT_USER,
        L"Software\\Microsoft\\DirectX\\UserGpuPreferences",
        L"SRExtConfig",
        RRF_RT_REG_DWORD,
        nullptr,
        &cfgVal,
        &cfgSize);
    if (st == ERROR_SUCCESS) {
        std::printf("[Registry] SRExtConfig = 0x%08X (bTreatUnknownAsLnlptl=%d)\n",
                    cfgVal, (cfgVal & 0x04000000) ? 1 : 0);
    } else {
        std::printf("[Registry] SRExtConfig not set (default 0x00002000, bTreatUnknownAsLnlptl=0)\n");
    }

    const wchar_t* dllPath = (argc >= 2) ? argv[1] : L"SuperResExt.dll";
    std::wprintf(L"[Probe] Loading %ls ...\n", dllPath);

    // Ensure DLL directory is on search path for onnxruntime.dll / openvino.dll
    std::wstring pathStr(dllPath);
    auto slash = pathStr.find_last_of(L"\\/");
    if (slash != std::wstring::npos) {
        std::wstring dir = pathStr.substr(0, slash);
        SetDllDirectoryW(dir.c_str());
    }

    HMODULE hMod = LoadLibraryExW(dllPath, nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!hMod) {
        std::printf("[Probe] LoadLibraryExW failed: %lu\n", GetLastError());
        return 1;
    }
    std::printf("[Probe] Loaded SuperResExt.dll at %p\n", hMod);

    auto pGetProps = reinterpret_cast<PFN_DSRExGetProperties>(GetProcAddress(hMod, "DSRExGetProperties"));
    auto pGetTable = reinterpret_cast<PFN_DSRExGetVersionedFunctionTable>(GetProcAddress(hMod, "DSRExGetVersionedFunctionTable"));
    if (!pGetProps || !pGetTable) {
        std::printf("[Probe] Missing exports!\n");
        return 2;
    }

    uint32_t props = 0xDEADBEEF;
    pGetProps(&props);
    std::printf("[Probe] DSRExGetProperties returned: 0x%08X (%u)\n", props, props);

    void* ftable[13] = {};
    HRESULT hr = pGetTable(2, ftable, sizeof(ftable));
    std::printf("[Probe] DSRExGetVersionedFunctionTable(v2) hr=0x%08X\n", static_cast<unsigned>(hr));

    // Also try calling ftable[0] (GetNumVariants) if present
    typedef uint32_t(__cdecl* PFN_GetNumVariants)();
    typedef HRESULT(__cdecl* PFN_GetVariantDesc)(uint32_t idx, uint32_t size, void* outDesc);
    typedef HRESULT(__cdecl* PFN_CreateEngine)(uint32_t idx, ID3D12Device* dev, const GUID* guid, void** outEngine);
    typedef HRESULT(__cdecl* PFN_DestroyEngine)(void* engine);
    typedef HRESULT(__cdecl* PFN_CreateUpscaler)(void* engine, ID3D12CommandQueue* queue, void** outUpscaler);
    typedef HRESULT(__cdecl* PFN_DestroyUpscaler)(void* upscaler);
    typedef HRESULT(__cdecl* PFN_ExecuteUpscaler)(void* upscaler, const void* params);

    if (SUCCEEDED(hr) && ftable[0]) {
        uint32_t numVar = reinterpret_cast<PFN_GetNumVariants>(ftable[0])();
        std::printf("[Probe] GetNumVariants() = %u\n", numVar);

        bool doCompile    = (argc >= 3 && _wcsicmp(argv[2], L"--compile") == 0);
        bool doCompileAll = (argc >= 3 && _wcsicmp(argv[2], L"--compile-all") == 0);
        bool doBench      = (argc >= 3 && _wcsicmp(argv[2], L"--bench") == 0);
        uint32_t benchFrames = (doBench && argc >= 4) ? static_cast<uint32_t>(_wtoi(argv[3])) : 30;
        if ((doCompile || doCompileAll || doBench) && numVar > 0 && ftable[1] && ftable[3]) {
            ComPtr<IDXGIFactory6> factory;
            ComPtr<IDXGIAdapter1> adapter;
            ComPtr<ID3D12Device> d3dDev;
            if (SUCCEEDED(CreateDXGIFactory2(0, IID_PPV_ARGS(&factory))) &&
                SUCCEEDED(factory->EnumAdapterByGpuPreference(0, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IID_PPV_ARGS(&adapter))) &&
                SUCCEEDED(D3D12CreateDevice(adapter.Get(), D3D_FEATURE_LEVEL_12_0, IID_PPV_ARGS(&d3dDev))))
            {
                auto pGetDesc = reinterpret_cast<PFN_GetVariantDesc>(ftable[1]);
                auto pCreate  = reinterpret_cast<PFN_CreateEngine>(ftable[3]);
                auto pDestroy = reinterpret_cast<PFN_DestroyEngine>(ftable[4]);
                auto pCreateUp  = reinterpret_cast<PFN_CreateUpscaler>(ftable[5]);
                auto pDestroyUp = reinterpret_cast<PFN_DestroyUpscaler>(ftable[6]);
                auto pExecuteUp = reinterpret_cast<PFN_ExecuteUpscaler>(ftable[8]);

                uint32_t limit = doCompileAll ? numVar : 1;
                for (uint32_t idx = 0; idx < limit; ++idx) {
                    uint8_t descBuf[512] = {};
                    HRESULT dhr = pGetDesc(idx, sizeof(descBuf), descBuf);
                    std::printf("[Compile] GetVariantDesc(%u) hr=0x%08X\n", idx, static_cast<unsigned>(dhr));
                    if (SUCCEEDED(dhr)) {
                        struct UpscalerSettings {
                            GUID variantId;     // 0x00
                            uint32_t targetFmt; // 0x10
                            uint32_t sourceFmt; // 0x14
                            uint32_t sourceW;   // 0x18
                            uint32_t sourceH;   // 0x1C
                            uint32_t targetW;   // 0x20
                            uint32_t targetH;   // 0x24
                            uint32_t flags;     // 0x28
                            uint32_t outW;      // 0x2C
                            uint32_t outH;      // 0x30
                            uint32_t pad[6];
                        } settings{};
                        memcpy(&settings.variantId, descBuf, sizeof(GUID));
                        settings.targetFmt = 28; // DXGI_FORMAT_R8G8B8A8_UNORM
                        settings.sourceFmt = 28;
                        settings.sourceW   = 1280;
                        settings.sourceH   = 800;
                        settings.targetW   = 1920;
                        settings.targetH   = 1200;
                        settings.outW      = 1920;
                        settings.outH      = 1200;
                        void* engine = nullptr;
                        std::printf("[Compile] Compiling variant %u on Intel NPU 4000 (OpenVINO)...\n", idx);
                        std::fflush(stdout);
                        HRESULT chr = pCreate(idx, d3dDev.Get(), reinterpret_cast<const GUID*>(&settings), &engine);
                        std::printf("[Compile] CreateEngine(%u) hr=0x%08X, engine=%p\n",
                                    idx, static_cast<unsigned>(chr), engine);

                        if (SUCCEEDED(chr) && engine && doBench && pCreateUp && pExecuteUp) {
                            D3D12_COMMAND_QUEUE_DESC qd{};
                            qd.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
                            ComPtr<ID3D12CommandQueue> queue;
                            d3dDev->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue));

                            uint8_t upscalerBuf[256] = {};
                            HRESULT uhr = pCreateUp(engine, queue.Get(), reinterpret_cast<void**>(upscalerBuf));
                            void* upscaler = *reinterpret_cast<void**>(upscalerBuf);
                            std::printf("[Bench] CreateUpscaler hr=0x%08X, upscaler=%p\n", static_cast<unsigned>(uhr), upscaler);
                            std::fflush(stdout);
                            if (SUCCEEDED(uhr) && upscaler) {
                                D3D12_HEAP_PROPERTIES hp{};
                                hp.Type = D3D12_HEAP_TYPE_DEFAULT;
                                D3D12_RESOURCE_DESC rd{};
                                rd.Dimension = D3D12_RESOURCE_DIMENSION_TEXTURE2D;
                                rd.Width = 1920;
                                rd.Height = 1200;
                                rd.DepthOrArraySize = 1;
                                rd.MipLevels = 1;
                                rd.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
                                rd.SampleDesc.Count = 1;
                                rd.Flags = D3D12_RESOURCE_FLAG_ALLOW_UNORDERED_ACCESS | D3D12_RESOURCE_FLAG_ALLOW_RENDER_TARGET;

                                ComPtr<ID3D12Resource> srcTex, dstTex;
                                d3dDev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd, D3D12_RESOURCE_STATE_COMMON, nullptr, IID_PPV_ARGS(&srcTex));
                                d3dDev->CreateCommittedResource(&hp, D3D12_HEAP_FLAG_NONE, &rd, D3D12_RESOURCE_STATE_COMMON, nullptr, IID_PPV_ARGS(&dstTex));

                                ComPtr<ID3D12CommandAllocator> alloc;
                                ComPtr<ID3D12GraphicsCommandList> cmd;
                                d3dDev->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&alloc));
                                d3dDev->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc.Get(), nullptr, IID_PPV_ARGS(&cmd));
                                cmd->Close();

                                ComPtr<ID3D12Fence> fence;
                                d3dDev->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&fence));
                                HANDLE evt = CreateEventW(nullptr, FALSE, FALSE, nullptr);
                                UINT64 fv = 0;

                                struct ExecParams {
                                    ID3D12Resource* src; // 0x00
                                    RECT srcRect;        // 0x08
                                    ID3D12Resource* dst; // 0x18
                                    RECT dstRect;        // 0x20
                                    uint32_t pad[8];
                                } ep{};
                                ep.src = srcTex.Get();
                                ep.srcRect = { 0, 0, 1920, 1200 };
                                ep.dst = dstTex.Get();
                                ep.dstRect = { 0, 0, 1920, 1200 };

                                // 5 warmup frames
                                HRESULT ehr = S_OK;
                                for (uint32_t w = 0; w < 5; ++w) {
                                    ehr = pExecuteUp(upscaler, &ep);
                                    if (FAILED(ehr)) break;
                                }
                                std::printf("[Bench] Warmup hr=0x%08X\n", static_cast<unsigned>(ehr));
                                std::fflush(stdout);
                                if (SUCCEEDED(ehr)) {
                                    auto t0 = std::chrono::steady_clock::now();
                                    for (uint32_t f = 0; f < benchFrames; ++f) {
                                        ehr = pExecuteUp(upscaler, &ep);
                                        if (FAILED(ehr)) break;
                                    }
                                    auto t1 = std::chrono::steady_clock::now();
                                    double totalMs = std::chrono::duration<double, std::milli>(t1 - t0).count();
                                    double avgMs = totalMs / benchFrames;
                                    std::printf("[Bench] %u frames in %.1f ms -> %.2f ms/frame (%.1f FPS) on Lunar Lake NPU 4000!\n",
                                                benchFrames, totalMs, avgMs, 1000.0 / avgMs);
                                }
                                CloseHandle(evt);
                                if (pDestroyUp) pDestroyUp(upscaler);
                            }
                        }

                        if (SUCCEEDED(chr) && engine && pDestroy) {
                            pDestroy(engine);
                        }
                    }
                }
            }
        }
    }

    FreeLibrary(hMod);
    return FAILED(hr) ? 3 : 0;
}
