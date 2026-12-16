// test_dx12_autosr.cpp — Minimal D3D12 SwapChain test harness to verify
// Windows Automatic Super Resolution (dxgi.dll -> SuperResExt.dll -> Intel NPU 4000).

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <d3d12.h>
#include <dxgi1_6.h>
#include <wrl/client.h>
#include <cstdio>
#include <cstdint>
#include <chrono>

#pragma comment(lib, "d3d12.lib")
#pragma comment(lib, "dxgi.lib")
#pragma comment(lib, "user32.lib")

using Microsoft::WRL::ComPtr;

static LRESULT CALLBACK WndProc(HWND hWnd, UINT msg, WPARAM wParam, LPARAM lParam) {
    if (msg == WM_DESTROY) {
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hWnd, msg, wParam, lParam);
}

int wmain(int argc, wchar_t** argv) {
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    UINT width  = (argc >= 2) ? static_cast<UINT>(_wtoi(argv[1])) : 1280;
    UINT height = (argc >= 3) ? static_cast<UINT>(_wtoi(argv[2])) : 800;
    UINT frames = (argc >= 4) ? static_cast<UINT>(_wtoi(argv[3])) : 30;

    std::printf("=== AutoSRLNL DX12 SwapChain Test (%ux%u, %u frames) ===\n", width, height, frames);

    WNDCLASSEXW wc{};
    wc.cbSize = sizeof(wc);
    wc.lpfnWndProc = WndProc;
    wc.hInstance = GetModuleHandleW(nullptr);
    wc.lpszClassName = L"AutoSRLNLTestWnd";
    RegisterClassExW(&wc);

    // Fullscreen-sized borderless window at lower internal swapchain resolution
    int screenW = GetSystemMetrics(SM_CXSCREEN);
    int screenH = GetSystemMetrics(SM_CYSCREEN);
    std::printf("[Display] Primary screen: %dx%d\n", screenW, screenH);

    HWND hWnd = CreateWindowExW(
        0, wc.lpszClassName, L"AutoSRLNL DX12 Test",
        WS_POPUP | WS_VISIBLE,
        0, 0, screenW, screenH,
        nullptr, nullptr, wc.hInstance, nullptr);
    if (!hWnd) {
        std::printf("[Error] CreateWindowExW failed: %lu\n", GetLastError());
        return 1;
    }

    ComPtr<IDXGIFactory6> factory;
    HRESULT hr = CreateDXGIFactory2(0, IID_PPV_ARGS(&factory));
    if (FAILED(hr)) {
        std::printf("[Error] CreateDXGIFactory2 failed: 0x%08X\n", static_cast<unsigned>(hr));
        return 1;
    }

    ComPtr<IDXGIAdapter1> adapter;
    hr = factory->EnumAdapterByGpuPreference(0, DXGI_GPU_PREFERENCE_HIGH_PERFORMANCE, IID_PPV_ARGS(&adapter));
    if (FAILED(hr)) {
        std::printf("[Error] EnumAdapterByGpuPreference failed: 0x%08X\n", static_cast<unsigned>(hr));
        return 1;
    }

    DXGI_ADAPTER_DESC1 desc{};
    adapter->GetDesc1(&desc);
    std::wprintf(L"[GPU] %ls (VEN=0x%04X, DEV=0x%04X)\n", desc.Description, desc.VendorId, desc.DeviceId);

    ComPtr<ID3D12Device> device;
    hr = D3D12CreateDevice(adapter.Get(), D3D_FEATURE_LEVEL_12_0, IID_PPV_ARGS(&device));
    if (FAILED(hr)) {
        std::printf("[Error] D3D12CreateDevice failed: 0x%08X\n", static_cast<unsigned>(hr));
        return 1;
    }

    D3D12_COMMAND_QUEUE_DESC qd{};
    qd.Type = D3D12_COMMAND_LIST_TYPE_DIRECT;
    ComPtr<ID3D12CommandQueue> queue;
    hr = device->CreateCommandQueue(&qd, IID_PPV_ARGS(&queue));
    if (FAILED(hr)) return 1;

    DXGI_SWAP_CHAIN_DESC1 scd{};
    scd.Width = width;
    scd.Height = height;
    scd.Format = DXGI_FORMAT_R8G8B8A8_UNORM;
    scd.BufferCount = 2;
    scd.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT;
    scd.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
    scd.SampleDesc.Count = 1;
    scd.Scaling = DXGI_SCALING_STRETCH;

    ComPtr<IDXGISwapChain1> sc1;
    hr = factory->CreateSwapChainForHwnd(queue.Get(), hWnd, &scd, nullptr, nullptr, &sc1);
    if (FAILED(hr)) {
        std::printf("[Error] CreateSwapChainForHwnd failed: 0x%08X\n", static_cast<unsigned>(hr));
        return 1;
    }

    ComPtr<IDXGISwapChain3> sc;
    sc1.As(&sc);

    if (argc >= 5 && _wcsicmp(argv[4], L"--fullscreen") == 0) {
        HRESULT fsHr = sc->SetFullscreenState(TRUE, nullptr);
        std::printf("[Display] SetFullscreenState(TRUE) hr=0x%08X\n", static_cast<unsigned>(fsHr));
    }

    // Create RTV heap
    D3D12_DESCRIPTOR_HEAP_DESC hd{};
    hd.NumDescriptors = 2;
    hd.Type = D3D12_DESCRIPTOR_HEAP_TYPE_RTV;
    ComPtr<ID3D12DescriptorHeap> rtvHeap;
    device->CreateDescriptorHeap(&hd, IID_PPV_ARGS(&rtvHeap));
    UINT rtvStep = device->GetDescriptorHandleIncrementSize(D3D12_DESCRIPTOR_HEAP_TYPE_RTV);

    ComPtr<ID3D12Resource> rts[2];
    for (UINT i = 0; i < 2; ++i) {
        sc->GetBuffer(i, IID_PPV_ARGS(&rts[i]));
        D3D12_CPU_DESCRIPTOR_HANDLE h = rtvHeap->GetCPUDescriptorHandleForHeapStart();
        h.ptr += i * rtvStep;
        device->CreateRenderTargetView(rts[i].Get(), nullptr, h);
    }

    ComPtr<ID3D12CommandAllocator> alloc;
    device->CreateCommandAllocator(D3D12_COMMAND_LIST_TYPE_DIRECT, IID_PPV_ARGS(&alloc));
    ComPtr<ID3D12GraphicsCommandList> cmd;
    device->CreateCommandList(0, D3D12_COMMAND_LIST_TYPE_DIRECT, alloc.Get(), nullptr, IID_PPV_ARGS(&cmd));
    cmd->Close();

    ComPtr<ID3D12Fence> fence;
    device->CreateFence(0, D3D12_FENCE_FLAG_NONE, IID_PPV_ARGS(&fence));
    HANDLE evt = CreateEventW(nullptr, FALSE, FALSE, nullptr);
    UINT64 fenceVal = 0;

    auto t0 = std::chrono::steady_clock::now();
    for (UINT f = 0; f < frames; ++f) {
        MSG msg{};
        while (PeekMessageW(&msg, nullptr, 0, 0, PM_REMOVE)) {
            TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        UINT idx = sc->GetCurrentBackBufferIndex();
        alloc->Reset();
        cmd->Reset(alloc.Get(), nullptr);

        D3D12_RESOURCE_BARRIER b{};
        b.Type = D3D12_RESOURCE_BARRIER_TYPE_TRANSITION;
        b.Transition.pResource = rts[idx].Get();
        b.Transition.StateBefore = D3D12_RESOURCE_STATE_PRESENT;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_RENDER_TARGET;
        b.Transition.Subresource = D3D12_RESOURCE_BARRIER_ALL_SUBRESOURCES;
        cmd->ResourceBarrier(1, &b);

        D3D12_CPU_DESCRIPTOR_HANDLE rtv = rtvHeap->GetCPUDescriptorHandleForHeapStart();
        rtv.ptr += idx * rtvStep;
        float color[4] = { 0.1f + 0.02f * (f % 20), 0.3f, 0.6f, 1.0f };
        cmd->ClearRenderTargetView(rtv, color, 0, nullptr);

        b.Transition.StateBefore = D3D12_RESOURCE_STATE_RENDER_TARGET;
        b.Transition.StateAfter = D3D12_RESOURCE_STATE_PRESENT;
        cmd->ResourceBarrier(1, &b);
        cmd->Close();

        ID3D12CommandList* lists[] = { cmd.Get() };
        queue->ExecuteCommandLists(1, lists);
        sc->Present(0, 0);

        ++fenceVal;
        queue->Signal(fence.Get(), fenceVal);
        if (fence->GetCompletedValue() < fenceVal) {
            fence->SetEventOnCompletion(fenceVal, evt);
            WaitForSingleObject(evt, 5000);
        }
    }
    auto t1 = std::chrono::steady_clock::now();
    double ms = std::chrono::duration<double, std::milli>(t1 - t0).count();

    HMODULE hSrExt = GetModuleHandleW(L"SuperResExt.dll");
    HMODULE hOrt   = GetModuleHandleW(L"onnxruntime.dll");
    HMODULE hNpu   = GetModuleHandleW(L"openvino_intel_npu_plugin.dll");

    std::printf("[Result] Rendered %u frames in %.1f ms (%.1f FPS)\n", frames, ms, frames * 1000.0 / ms);
    std::printf("[Modules] SuperResExt.dll=%p | onnxruntime.dll=%p | openvino_intel_npu_plugin.dll=%p\n",
                hSrExt, hOrt, hNpu);

    CloseHandle(evt);
    DestroyWindow(hWnd);
    return 0;
}
