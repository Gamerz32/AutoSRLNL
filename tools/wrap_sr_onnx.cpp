// wrap_sr_onnx.cpp — Wraps a trained UINT8 NCHW 3-channel SR ONNX model (e.g.
// Qualcomm AI Hub QuickSRNetSmall w8a8 or XLSR w8a8) into Windows Auto SR's
// exact UINT8 NHWC [1, H, W, 4] -> UINT8 NHWC [1, H, W, 4] contract, inlining
// external .data weights into a single self-contained .onnx file.

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>
#include <vector>

namespace pb {

struct Slice {
    const uint8_t* ptr;
    size_t len;
};

static bool read_varint(const uint8_t* data, size_t len, size_t& pos, uint64_t& out) {
    out = 0;
    int shift = 0;
    while (pos < len && shift < 64) {
        uint8_t b = data[pos++];
        out |= static_cast<uint64_t>(b & 0x7F) << shift;
        if ((b & 0x80) == 0) return true;
        shift += 7;
    }
    return false;
}

static bool skip_field(const uint8_t* data, size_t len, size_t& pos, uint32_t wire) {
    uint64_t v = 0;
    switch (wire) {
        case 0: return read_varint(data, len, pos, v);
        case 1: if (pos + 8 > len) return false; pos += 8; return true;
        case 2: if (!read_varint(data, len, pos, v) || pos + v > len) return false; pos += static_cast<size_t>(v); return true;
        case 5: if (pos + 4 > len) return false; pos += 4; return true;
        default: return false;
    }
}

static void write_varint(std::vector<uint8_t>& out, uint64_t v) {
    while (v >= 0x80) {
        out.push_back(static_cast<uint8_t>((v & 0x7F) | 0x80));
        v >>= 7;
    }
    out.push_back(static_cast<uint8_t>(v));
}

static void write_tag(std::vector<uint8_t>& out, uint32_t field, uint32_t wire) {
    write_varint(out, (static_cast<uint64_t>(field) << 3) | wire);
}

static void write_int64(std::vector<uint8_t>& out, uint32_t field, int64_t v) {
    write_tag(out, field, 0);
    write_varint(out, static_cast<uint64_t>(v));
}

static void write_string(std::vector<uint8_t>& out, uint32_t field, const std::string& s) {
    write_tag(out, field, 2);
    write_varint(out, s.size());
    out.insert(out.end(), s.begin(), s.end());
}

static void write_bytes(std::vector<uint8_t>& out, uint32_t field, const uint8_t* ptr, size_t len) {
    write_tag(out, field, 2);
    write_varint(out, len);
    out.insert(out.end(), ptr, ptr + len);
}

static void write_bytes(std::vector<uint8_t>& out, uint32_t field, const std::vector<uint8_t>& b) {
    write_bytes(out, field, b.data(), b.size());
}

} // namespace pb

constexpr int64_t ONNX_FLOAT  = 1;
constexpr int64_t ONNX_UINT8  = 2;
constexpr int64_t ONNX_INT64  = 7;

constexpr int64_t ATTR_INT    = 2;
constexpr int64_t ATTR_STRING = 3;
constexpr int64_t ATTR_INTS   = 7;

static std::vector<uint8_t> make_attr_int(const std::string& name, int64_t val) {
    std::vector<uint8_t> a;
    pb::write_string(a, 1, name);
    pb::write_int64(a, 3, val);
    pb::write_int64(a, 20, ATTR_INT);
    return a;
}

static std::vector<uint8_t> make_attr_str(const std::string& name, const std::string& val) {
    std::vector<uint8_t> a;
    pb::write_string(a, 1, name);
    pb::write_string(a, 4, val);
    pb::write_int64(a, 20, ATTR_STRING);
    return a;
}

static std::vector<uint8_t> make_attr_ints(const std::string& name, const std::vector<int64_t>& vals) {
    std::vector<uint8_t> a;
    pb::write_string(a, 1, name);
    for (int64_t v : vals) pb::write_int64(a, 8, v);
    pb::write_int64(a, 20, ATTR_INTS);
    return a;
}

static std::vector<uint8_t> make_node(
    const std::string& op_type,
    const std::string& name,
    const std::vector<std::string>& inputs,
    const std::vector<std::string>& outputs,
    const std::vector<std::vector<uint8_t>>& attrs = {})
{
    std::vector<uint8_t> n;
    for (const auto& s : inputs)  pb::write_string(n, 1, s);
    for (const auto& s : outputs) pb::write_string(n, 2, s);
    pb::write_string(n, 3, name);
    pb::write_string(n, 4, op_type);
    for (const auto& a : attrs)   pb::write_bytes(n, 5, a);
    return n;
}

static std::vector<uint8_t> make_value_info(const std::string& name, int64_t elem_type, const std::vector<int64_t>& dims) {
    std::vector<uint8_t> shape;
    for (int64_t d : dims) {
        std::vector<uint8_t> dim;
        pb::write_int64(dim, 1, d);
        pb::write_bytes(shape, 1, dim);
    }
    std::vector<uint8_t> tt;
    pb::write_int64(tt, 1, elem_type);
    pb::write_bytes(tt, 2, shape);
    std::vector<uint8_t> tp;
    pb::write_bytes(tp, 1, tt);
    std::vector<uint8_t> vi;
    pb::write_string(vi, 1, name);
    pb::write_bytes(vi, 2, tp);
    return vi;
}

static std::vector<uint8_t> make_tensor_int64(const std::string& name, const std::vector<int64_t>& vals) {
    std::vector<uint8_t> t;
    pb::write_int64(t, 1, static_cast<int64_t>(vals.size()));
    pb::write_int64(t, 2, ONNX_INT64);
    pb::write_string(t, 8, name);
    std::vector<uint8_t> raw(vals.size() * 8);
    if (!vals.empty()) std::memcpy(raw.data(), vals.data(), raw.size());
    pb::write_bytes(t, 9, raw);
    return t;
}

static std::vector<uint8_t> make_tensor_float(const std::string& name, const std::vector<float>& vals) {
    std::vector<uint8_t> t;
    pb::write_int64(t, 1, static_cast<int64_t>(vals.size()));
    pb::write_int64(t, 2, ONNX_FLOAT);
    pb::write_string(t, 8, name);
    std::vector<uint8_t> raw(vals.size() * 4);
    if (!vals.empty()) std::memcpy(raw.data(), vals.data(), raw.size());
    pb::write_bytes(t, 9, raw);
    return t;
}

// Rewrites a TensorProto: if data_location == 1 (EXTERNAL), loads bytes from baseDir/location
// into raw_data (field 9) and strips external_data (field 13) & data_location (field 14).
static std::vector<uint8_t> inline_tensor_external_data(
    const uint8_t* data, size_t len, const std::string& baseDir)
{
    std::vector<uint8_t> kept;
    bool isExternal = false;
    std::string extLoc;
    uint64_t extOff = 0, extLen = 0;

    size_t pos = 0;
    while (pos < len) {
        size_t fieldStart = pos;
        uint64_t tag = 0;
        if (!pb::read_varint(data, len, pos, tag)) break;
        uint32_t field = static_cast<uint32_t>(tag >> 3);
        uint32_t wire  = static_cast<uint32_t>(tag & 7);

        if (field == 14 && wire == 0) {
            uint64_t locEnum = 0;
            pb::read_varint(data, len, pos, locEnum);
            if (locEnum == 1) isExternal = true;
            continue;
        }
        if (field == 13 && wire == 2) {
            uint64_t kvLen = 0;
            pb::read_varint(data, len, pos, kvLen);
            size_t kvEnd = pos + static_cast<size_t>(kvLen);
            std::string k, v;
            while (pos < kvEnd) {
                uint64_t ktag = 0;
                pb::read_varint(data, kvEnd, pos, ktag);
                uint32_t kf = static_cast<uint32_t>(ktag >> 3);
                uint32_t kw = static_cast<uint32_t>(ktag & 7);
                if (kw == 2) {
                    uint64_t sl = 0;
                    pb::read_varint(data, kvEnd, pos, sl);
                    std::string s(reinterpret_cast<const char*>(data + pos), static_cast<size_t>(sl));
                    pos += static_cast<size_t>(sl);
                    if (kf == 1) k = s;
                    else if (kf == 2) v = s;
                } else {
                    pb::skip_field(data, kvEnd, pos, kw);
                }
            }
            if (k == "location") extLoc = v;
            else if (k == "offset") extOff = std::stoull(v);
            else if (k == "length") extLen = std::stoull(v);
            continue;
        }
        if (!pb::skip_field(data, len, pos, wire)) break;
        kept.insert(kept.end(), data + fieldStart, data + pos);
    }

    if (isExternal && !extLoc.empty()) {
        std::string fullPath = baseDir.empty() ? extLoc : (baseDir + "\\" + extLoc);
        std::ifstream ef(fullPath, std::ios::binary);
        if (!ef) {
            std::fprintf(stderr, "ERROR: Failed to open external weight file: %s\n", fullPath.c_str());
            std::exit(2);
        }
        if (extLen == 0) {
            ef.seekg(0, std::ios::end);
            extLen = static_cast<uint64_t>(ef.tellg()) - extOff;
        }
        ef.seekg(static_cast<std::streamoff>(extOff), std::ios::beg);
        std::vector<uint8_t> raw(static_cast<size_t>(extLen));
        ef.read(reinterpret_cast<char*>(raw.data()), static_cast<std::streamsize>(extLen));
        pb::write_bytes(kept, 9, raw);
    }
    return kept;
}

static std::string extract_first_string_field(const uint8_t* data, size_t len, uint32_t targetField) {
    size_t pos = 0;
    while (pos < len) {
        uint64_t tag = 0;
        if (!pb::read_varint(data, len, pos, tag)) break;
        uint32_t field = static_cast<uint32_t>(tag >> 3);
        uint32_t wire  = static_cast<uint32_t>(tag & 7);
        if (field == targetField && wire == 2) {
            uint64_t sl = 0;
            pb::read_varint(data, len, pos, sl);
            return std::string(reinterpret_cast<const char*>(data + pos), static_cast<size_t>(sl));
        }
        if (!pb::skip_field(data, len, pos, wire)) break;
    }
    return "";
}

int main(int argc, char** argv) {
    if (argc < 6) {
        std::fprintf(stderr, "Usage: %s <src.onnx> <out.onnx> <dst_width> <dst_height> <scale_factor>\n", argv[0]);
        return 1;
    }
    std::string srcPath = argv[1];
    std::string outPath = argv[2];
    int64_t dstW = std::atoll(argv[3]);
    int64_t dstH = std::atoll(argv[4]);
    int64_t scale = std::atoll(argv[5]);
    if (scale <= 0 || (dstW % scale) != 0 || (dstH % scale) != 0) {
        std::fprintf(stderr, "ERROR: dstW (%lld) and dstH (%lld) must be divisible by scale (%lld)\n", dstW, dstH, scale);
        return 1;
    }

    std::string baseDir;
    auto slash = srcPath.find_last_of("\\/");
    if (slash != std::string::npos) baseDir = srcPath.substr(0, slash);

    std::ifstream in(srcPath, std::ios::binary);
    if (!in) {
        std::fprintf(stderr, "ERROR: Cannot open %s\n", srcPath.c_str());
        return 1;
    }
    std::vector<uint8_t> modelBytes((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());

    // Parse ModelProto top-level fields, locate GraphProto (field 7)
    std::vector<uint8_t> outModel;
    size_t pos = 0;
    while (pos < modelBytes.size()) {
        size_t fieldStart = pos;
        uint64_t tag = 0;
        if (!pb::read_varint(modelBytes.data(), modelBytes.size(), pos, tag)) break;
        uint32_t field = static_cast<uint32_t>(tag >> 3);
        uint32_t wire  = static_cast<uint32_t>(tag & 7);

        if (field == 7 && wire == 2) {
            uint64_t gLen = 0;
            pb::read_varint(modelBytes.data(), modelBytes.size(), pos, gLen);
            const uint8_t* gData = modelBytes.data() + pos;
            pos += static_cast<size_t>(gLen);

            // Parse original GraphProto
            std::vector<std::vector<uint8_t>> origNodes;
            std::vector<std::vector<uint8_t>> origInits;
            std::string origInName, origOutName;

            size_t gp = 0;
            while (gp < gLen) {
                uint64_t gtag = 0;
                if (!pb::read_varint(gData, gLen, gp, gtag)) break;
                uint32_t gf = static_cast<uint32_t>(gtag >> 3);
                uint32_t gw = static_cast<uint32_t>(gtag & 7);
                if (gw == 2) {
                    uint64_t fl = 0;
                    pb::read_varint(gData, gLen, gp, fl);
                    const uint8_t* fp = gData + gp;
                    gp += static_cast<size_t>(fl);

                    if (gf == 1) {
                        origNodes.emplace_back(fp, fp + fl);
                    } else if (gf == 5) {
                        origInits.push_back(inline_tensor_external_data(fp, static_cast<size_t>(fl), baseDir));
                    } else if (gf == 11 && origInName.empty()) {
                        origInName = extract_first_string_field(fp, static_cast<size_t>(fl), 1);
                    } else if (gf == 12 && origOutName.empty()) {
                        origOutName = extract_first_string_field(fp, static_cast<size_t>(fl), 1);
                    }
                    // Intentionally drop field 13 (value_info) so shapes re-infer cleanly at new resolution!
                } else {
                    pb::skip_field(gData, gLen, gp, gw);
                }
            }

            if (origInName.empty() || origOutName.empty()) {
                std::fprintf(stderr, "ERROR: Could not detect original input/output tensor names\n");
                return 1;
            }
            std::printf("[Wrap] Original graph: %zu nodes, %zu initializers, '%s' -> '%s'\n",
                        origNodes.size(), origInits.size(), origInName.c_str(), origOutName.c_str());

            std::vector<uint8_t> newGraph;

            // --- Pre-processing (pure UINT8) ---
            // 1. Transpose input [1, H, W, 4] -> [1, 4, H, W]
            pb::write_bytes(newGraph, 1, make_node(
                "Transpose", "autosr_to_nchw", {"input"}, {"autosr_in_nchw"},
                { make_attr_ints("perm", {0, 3, 1, 2}) }
            ));
            // 2. Slice RGB [1, 3, H, W]
            pb::write_bytes(newGraph, 1, make_node(
                "Slice", "autosr_slice_rgb",
                {"autosr_in_nchw", "autosr_rgb_starts", "autosr_rgb_ends", "autosr_ch_axes"},
                {"autosr_rgb_full"}
            ));
            // 3. Slice Alpha [1, 1, H, W]
            pb::write_bytes(newGraph, 1, make_node(
                "Slice", "autosr_slice_alpha",
                {"autosr_in_nchw", "autosr_a_starts", "autosr_a_ends", "autosr_ch_axes"},
                {"autosr_alpha_full"}
            ));
            // 4. Downsample RGB [1, 3, H, W] -> [1, 3, H/scale, W/scale] via pure UINT8 strided Slice (steps=[scale, scale])
            pb::write_bytes(newGraph, 1, make_node(
                "Slice", "autosr_downscale_rgb",
                {"autosr_rgb_full", "autosr_hw_starts", "autosr_hw_ends", "autosr_hw_axes", "autosr_hw_steps"},
                {origInName}
            ));

            // --- Original trained SR graph nodes ---
            for (const auto& n : origNodes) {
                pb::write_bytes(newGraph, 1, n);
            }

            // --- Post-processing (pure UINT8) ---
            // 5. Concat [origOutName (RGB 1,3,H,W), autosr_alpha_full (1,1,H,W)] -> [1, 4, H, W]
            pb::write_bytes(newGraph, 1, make_node(
                "Concat", "autosr_concat_rgba",
                {origOutName, "autosr_alpha_full"},
                {"autosr_out_nchw"},
                { make_attr_int("axis", 1) }
            ));
            // 6. Transpose [1, 4, H, W] -> output [1, H, W, 4]
            pb::write_bytes(newGraph, 1, make_node(
                "Transpose", "autosr_to_nhwc",
                {"autosr_out_nchw"},
                {"output"},
                { make_attr_ints("perm", {0, 2, 3, 1}) }
            ));

            // Graph name
            pb::write_string(newGraph, 2, "main_graph");

            // Original initializers (with external .data inlined!) + wrapper initializers
            for (const auto& init : origInits) {
                pb::write_bytes(newGraph, 5, init);
            }
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_rgb_starts", {0}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_rgb_ends",   {3}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_a_starts",   {3}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_a_ends",     {4}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_ch_axes",    {1}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_hw_starts", {0, 0}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_hw_ends",   {dstH, dstW}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_hw_axes",   {2, 3}));
            pb::write_bytes(newGraph, 5, make_tensor_int64("autosr_hw_steps",  {scale, scale}));

            // New Auto SR inputs & outputs: UINT8 NHWC [1, dstH, dstW, 4]
            pb::write_bytes(newGraph, 11, make_value_info("input",  ONNX_UINT8, {1, dstH, dstW, 4}));
            pb::write_bytes(newGraph, 12, make_value_info("output", ONNX_UINT8, {1, dstH, dstW, 4}));

            pb::write_bytes(outModel, 7, newGraph);
        } else {
            if (!pb::skip_field(modelBytes.data(), modelBytes.size(), pos, wire)) break;
            outModel.insert(outModel.end(), modelBytes.begin() + fieldStart, modelBytes.begin() + pos);
        }
    }

    std::ofstream out(outPath, std::ios::binary);
    if (!out) {
        std::fprintf(stderr, "ERROR: Cannot write %s\n", outPath.c_str());
        return 1;
    }
    out.write(reinterpret_cast<const char*>(outModel.data()), static_cast<std::streamsize>(outModel.size()));
    std::printf("[Wrap] Wrote %s (%zu bytes) -> Auto SR UINT8 NHWC [1, %lld, %lld, 4] (internal %lldx%lld -> %lldx%lld, %lldx)\n",
                outPath.c_str(), outModel.size(), dstH, dstW, dstW / scale, dstH / scale, dstW, dstH, scale);
    return 0;
}
