// bench_npu_onnx.cpp — Benchmarks Auto SR ONNX models (UINT8 NHWC [1,H,W,4])
// directly on Intel Core Ultra Series 2 (Lunar Lake) NPU 4000 using the
// OpenVINO Execution Provider plugin from Microsoft.AutoSuperResolution.

#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cstdio>
#include <cstdlib>
#include <cstdint>
#include <cstring>
#include <chrono>
#include <string>
#include <vector>

#include "../build/onnxruntime_c_api.h"

#define CHECK_ORT(api, expr) do { \
    OrtStatus* _st = (expr); \
    if (_st != nullptr) { \
        std::fprintf(stderr, "[ORT ERROR] %s\n", (api)->GetErrorMessage(_st)); \
        (api)->ReleaseStatus(_st); \
        return 1; \
    } \
} while (0)

int wmain(int argc, wchar_t** argv) {
    if (argc < 5) {
        std::fprintf(stderr, "Usage: %s <runtime_dir> <model.onnx> <width> <height> [frames=30]\n", "bench_npu_onnx.exe");
        return 1;
    }

    std::wstring rtDir     = argv[1];
    std::wstring modelPath = argv[2];
    int64_t width          = _wtoi64(argv[3]);
    int64_t height         = _wtoi64(argv[4]);
    int frames             = (argc >= 6) ? _wtoi(argv[5]) : 30;

    SetDllDirectoryW(rtDir.c_str());
    std::wstring ortDll = rtDir + L"\\onnxruntime.dll";
    std::wstring ovEp   = rtDir + L"\\onnxruntime_providers_openvino_plugin.dll";

    HMODULE hOrt = LoadLibraryExW(ortDll.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!hOrt) {
        std::fprintf(stderr, "Failed to load onnxruntime.dll: %lu\n", GetLastError());
        return 1;
    }

    typedef const OrtApiBase* (ORT_API_CALL* PFN_OrtGetApiBase)();
    auto pGetBase = reinterpret_cast<PFN_OrtGetApiBase>(GetProcAddress(hOrt, "OrtGetApiBase"));
    const OrtApi* api = pGetBase()->GetApi(22);
    if (!api) {
        std::fprintf(stderr, "Failed to get OrtApi(22)\n");
        return 1;
    }

    OrtEnv* env = nullptr;
    CHECK_ORT(api, api->CreateEnv(ORT_LOGGING_LEVEL_WARNING, "AutoSRLNLBench", &env));
    CHECK_ORT(api, api->RegisterExecutionProviderLibrary(env, "OpenVINOExecutionProvider", ovEp.c_str()));

    const OrtEpDevice* const* epDevices = nullptr;
    size_t numDevices = 0;
    CHECK_ORT(api, api->GetEpDevices(env, &epDevices, &numDevices));

    const OrtEpDevice* npuDev = nullptr;
    for (size_t i = 0; i < numDevices; ++i) {
        const char* epName = api->EpDevice_EpName(epDevices[i]);
        const OrtHardwareDevice* hw = api->EpDevice_Device(epDevices[i]);
        OrtHardwareDeviceType hwType = api->HardwareDevice_Type(hw);
        if (std::strcmp(epName, "OpenVINOExecutionProvider") == 0 && hwType == OrtHardwareDeviceType_NPU) {
            npuDev = epDevices[i];
            break;
        }
    }
    if (!npuDev) {
        std::fprintf(stderr, "No OpenVINO NPU device found (found %zu EP devices)\n", numDevices);
        return 2;
    }

    OrtSessionOptions* opts = nullptr;
    CHECK_ORT(api, api->CreateSessionOptions(&opts));

    const char* optKeys[] = { "load_config" };
    const char* optVals[] = { "{\"NPU\": {\"NPU_QDQ_OPTIMIZATION\": \"YES\"}}" };
    const OrtEpDevice* selected[] = { npuDev };
    CHECK_ORT(api, api->SessionOptionsAppendExecutionProvider_V2(opts, env, selected, 1, optKeys, optVals, 1));

    auto tc0 = std::chrono::steady_clock::now();
    OrtSession* session = nullptr;
    CHECK_ORT(api, api->CreateSession(env, modelPath.c_str(), opts, &session));
    auto tc1 = std::chrono::steady_clock::now();
    double compileSec = std::chrono::duration<double>(tc1 - tc0).count();

    OrtMemoryInfo* memInfo = nullptr;
    CHECK_ORT(api, api->CreateCpuMemoryInfo(OrtArenaAllocator, OrtMemTypeDefault, &memInfo));

    int64_t shape[4] = { 1, height, width, 4 };
    size_t numBytes = static_cast<size_t>(width * height * 4);
    std::vector<uint8_t> inBuf(numBytes);
    std::vector<uint8_t> outBuf(numBytes, 0);

    // Fill synthetic test pattern (gradient + checkerboard + alpha=200)
    for (int64_t y = 0; y < height; ++y) {
        for (int64_t x = 0; x < width; ++x) {
            size_t idx = static_cast<size_t>((y * width + x) * 4);
            inBuf[idx + 0] = static_cast<uint8_t>((x * 255) / width);
            inBuf[idx + 1] = static_cast<uint8_t>((y * 255) / height);
            inBuf[idx + 2] = static_cast<uint8_t>(((x / 8 + y / 8) & 1) ? 220 : 40);
            inBuf[idx + 3] = 200;
        }
    }

    OrtValue* inTensor = nullptr;
    OrtValue* outTensor = nullptr;
    CHECK_ORT(api, api->CreateTensorWithDataAsOrtValue(memInfo, inBuf.data(), numBytes, shape, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_UINT8, &inTensor));
    CHECK_ORT(api, api->CreateTensorWithDataAsOrtValue(memInfo, outBuf.data(), numBytes, shape, 4, ONNX_TENSOR_ELEMENT_DATA_TYPE_UINT8, &outTensor));

    const char* inNames[]  = { "input" };
    const char* outNames[] = { "output" };

    // 5 warmup runs
    for (int w = 0; w < 5; ++w) {
        CHECK_ORT(api, api->Run(session, nullptr, inNames, &inTensor, 1, outNames, 1, &outTensor));
    }

    // Timed runs
    auto t0 = std::chrono::steady_clock::now();
    for (int f = 0; f < frames; ++f) {
        CHECK_ORT(api, api->Run(session, nullptr, inNames, &inTensor, 1, outNames, 1, &outTensor));
    }
    auto t1 = std::chrono::steady_clock::now();

    double totalMs = std::chrono::duration<double, std::milli>(t1 - t0).count();
    double avgMs   = totalMs / frames;
    double fps     = 1000.0 / avgMs;

    // Sanity check output & alpha preservation
    uint8_t sampleA = outBuf[(height / 2 * width + width / 2) * 4 + 3];
    uint64_t sumRgb = 0;
    for (size_t i = 0; i < numBytes; i += 4096) sumRgb += outBuf[i];

    std::wprintf(L"[Benchmark] %ls (%lldx%lld NHWC UINT8)\n", modelPath.c_str(), width, height);
    std::printf("  Compile time : %.2f s\n", compileSec);
    std::printf("  Avg latency  : %.2f ms/frame (%d frames in %.1f ms)\n", avgMs, frames, totalMs);
    std::printf("  Throughput   : %.1f FPS on Intel NPU 4000 (Lunar Lake)\n", fps);
    std::printf("  Sanity check : alpha=%u (expected 200), sample_sum=%llu\n", sampleA, static_cast<unsigned long long>(sumRgb));

    api->ReleaseValue(outTensor);
    api->ReleaseValue(inTensor);
    api->ReleaseMemoryInfo(memInfo);
    api->ReleaseSession(session);
    api->ReleaseSessionOptions(opts);
    api->ReleaseEnv(env);
    FreeLibrary(hOrt);
    return 0;
}
