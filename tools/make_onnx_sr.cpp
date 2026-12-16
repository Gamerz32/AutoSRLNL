// make_onnx_sr.cpp — Generates ONNX models matching Windows Auto SR's exact
// tensor contract: input UINT8 [1, H, W, 4] (NHWC) -> output UINT8 [1, H, W, 4] (NHWC)
// Zero external dependencies; writes standard ONNX Protobuf (IR v9, Opset 18).

#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <cmath>
#include <fstream>
#include <string>
#include <vector>

namespace pb {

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

static void write_bytes(std::vector<uint8_t>& out, uint32_t field, const std::vector<uint8_t>& b) {
    write_tag(out, field, 2);
    write_varint(out, b.size());
    out.insert(out.end(), b.begin(), b.end());
}

static void write_float(std::vector<uint8_t>& out, uint32_t field, float f) {
    write_tag(out, field, 5);
    uint32_t u = 0;
    std::memcpy(&u, &f, 4);
    out.push_back(static_cast<uint8_t>(u & 0xFF));
    out.push_back(static_cast<uint8_t>((u >> 8) & 0xFF));
    out.push_back(static_cast<uint8_t>((u >> 16) & 0xFF));
    out.push_back(static_cast<uint8_t>((u >> 24) & 0xFF));
}

static void write_packed_int64(std::vector<uint8_t>& out, uint32_t field, const std::vector<int64_t>& vals) {
    std::vector<uint8_t> buf;
    for (int64_t v : vals) write_varint(buf, static_cast<uint64_t>(v));
    write_bytes(out, field, buf);
}

static uint16_t float_to_fp16(float f) {
    uint32_t x = 0;
    std::memcpy(&x, &f, 4);
    uint32_t sign = (x >> 16) & 0x8000;
    int32_t exp = static_cast<int32_t>((x >> 23) & 0xFF) - 127 + 15;
    uint32_t mant = x & 0x007FFFFF;
    if (exp <= 0) {
        if (exp < -10) return static_cast<uint16_t>(sign);
        mant |= 0x00800000;
        uint32_t shift = static_cast<uint32_t>(14 - exp);
        return static_cast<uint16_t>(sign | (mant >> shift));
    } else if (exp >= 31) {
        return static_cast<uint16_t>(sign | 0x7C00);
    }
    return static_cast<uint16_t>(sign | (static_cast<uint32_t>(exp) << 10) | ((mant + 0x1000) >> 13));
}

} // namespace pb

// ONNX TensorProto DataType enum values
constexpr int64_t ONNX_FLOAT   = 1;
constexpr int64_t ONNX_UINT8   = 2;
constexpr int64_t ONNX_FLOAT16 = 10;

// AttributeProto::AttributeType
constexpr int64_t ATTR_INT  = 2;
constexpr int64_t ATTR_INTS = 7;

static std::vector<uint8_t> make_attr_int(const std::string& name, int64_t val) {
    std::vector<uint8_t> a;
    pb::write_string(a, 1, name);
    pb::write_int64(a, 3, val);
    pb::write_int64(a, 20, ATTR_INT);
    return a;
}

static std::vector<uint8_t> make_attr_ints(const std::string& name, const std::vector<int64_t>& vals) {
    std::vector<uint8_t> a;
    pb::write_string(a, 1, name);
    for (int64_t v : vals) pb::write_int64(a, 8, v); // AttributeProto.ints = field 8
    pb::write_int64(a, 20, ATTR_INTS);
    return a;
}

static std::vector<uint8_t> make_value_info(const std::string& name, int64_t elem_type, const std::vector<int64_t>& dims) {
    std::vector<uint8_t> shape;
    for (int64_t d : dims) {
        std::vector<uint8_t> dim;
        pb::write_int64(dim, 1, d);
        pb::write_bytes(shape, 1, dim);
    }
    std::vector<uint8_t> tensor_type;
    pb::write_int64(tensor_type, 1, elem_type);
    pb::write_bytes(tensor_type, 2, shape);

    std::vector<uint8_t> type_proto;
    pb::write_bytes(type_proto, 1, tensor_type);

    std::vector<uint8_t> vi;
    pb::write_string(vi, 1, name);
    pb::write_bytes(vi, 2, type_proto);
    return vi;
}

static std::vector<uint8_t> make_tensor_fp16(const std::string& name, const std::vector<int64_t>& dims, const std::vector<float>& vals) {
    std::vector<uint8_t> t;
    for (int64_t d : dims) pb::write_int64(t, 1, d);
    pb::write_int64(t, 2, ONNX_FLOAT16);
    pb::write_string(t, 8, name);
    std::vector<uint8_t> raw;
    raw.reserve(vals.size() * 2);
    for (float f : vals) {
        uint16_t h = pb::float_to_fp16(f);
        raw.push_back(static_cast<uint8_t>(h & 0xFF));
        raw.push_back(static_cast<uint8_t>((h >> 8) & 0xFF));
    }
    pb::write_bytes(t, 9, raw);
    return t;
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

// Builds a fast, NPU4000-native FP16 depthwise 3x3 detail-enhancement / sharpening
// model matching Auto SR's UINT8 NHWC [1, H, W, 4] -> UINT8 NHWC [1, H, W, 4] contract.
static std::vector<uint8_t> build_sr_onnx(int64_t width, int64_t height, float strength) {
    // Depthwise 3x3 Conv2D weights: shape [4, 1, 3, 3] (groups=4)
    // Channels 0,1,2 (R,G,B / B,G,R): 8-neighbor unsharp/detail-restoration kernel
    //   center = 1 + 4*s + 4*(s/4) = 1 + 5*s
    //   cardinal = -s, diagonal = -s/4   (sum = 1.0 exactly)
    // Channel 3 (Alpha): pure identity [0,0,0; 0,1,0; 0,0,0]
    float c_diag = -0.25f * strength;
    float c_card = -1.0f * strength;
    float c_mid  = 1.0f + 5.0f * strength;

    std::vector<float> w;
    for (int ch = 0; ch < 4; ++ch) {
        if (ch < 3) {
            float k[9] = {
                c_diag, c_card, c_diag,
                c_card, c_mid,  c_card,
                c_diag, c_card, c_diag
            };
            w.insert(w.end(), k, k + 9);
        } else {
            float k[9] = {
                0.f, 0.f, 0.f,
                0.f, 1.f, 0.f,
                0.f, 0.f, 0.f
            };
            w.insert(w.end(), k, k + 9);
        }
    }

    std::vector<uint8_t> graph;

    // 1. Cast input UINT8 -> FLOAT16
    pb::write_bytes(graph, 1, make_node(
        "Cast", "cast_in", {"input"}, {"x_fp16"},
        { make_attr_int("to", ONNX_FLOAT16) }
    ));

    // 2. Transpose NHWC [1,H,W,4] -> NCHW [1,4,H,W]
    pb::write_bytes(graph, 1, make_node(
        "Transpose", "to_nchw", {"x_fp16"}, {"x_nchw"},
        { make_attr_ints("perm", {0, 3, 1, 2}) }
    ));

    // 3. Depthwise 3x3 Conv (groups=4, pads=[1,1,1,1])
    pb::write_bytes(graph, 1, make_node(
        "Conv", "sr_conv", {"x_nchw", "conv_w"}, {"y_nchw"},
        {
            make_attr_int("group", 4),
            make_attr_ints("kernel_shape", {3, 3}),
            make_attr_ints("pads", {1, 1, 1, 1}),
            make_attr_ints("strides", {1, 1})
        }
    ));

    // 4. Clip to [0.0, 255.0] in FP16
    pb::write_bytes(graph, 1, make_node(
        "Clip", "clip_out", {"y_nchw", "clip_min", "clip_max"}, {"y_clip"}
    ));

    // 5. Transpose NCHW [1,4,H,W] -> NHWC [1,H,W,4]
    pb::write_bytes(graph, 1, make_node(
        "Transpose", "to_nhwc", {"y_clip"}, {"y_nhwc"},
        { make_attr_ints("perm", {0, 2, 3, 1}) }
    ));

    // 6. Cast FLOAT16 -> UINT8
    pb::write_bytes(graph, 1, make_node(
        "Cast", "cast_out", {"y_nhwc"}, {"output"},
        { make_attr_int("to", ONNX_UINT8) }
    ));

    // Graph name
    pb::write_string(graph, 2, "main_graph");

    // Initializers
    pb::write_bytes(graph, 5, make_tensor_fp16("conv_w", {4, 1, 3, 3}, w));
    pb::write_bytes(graph, 5, make_tensor_fp16("clip_min", {}, {0.0f}));
    pb::write_bytes(graph, 5, make_tensor_fp16("clip_max", {}, {255.0f}));

    // Inputs & Outputs: UINT8 NHWC [1, H, W, 4]
    pb::write_bytes(graph, 11, make_value_info("input", ONNX_UINT8, {1, height, width, 4}));
    pb::write_bytes(graph, 12, make_value_info("output", ONNX_UINT8, {1, height, width, 4}));

    // ModelProto
    std::vector<uint8_t> model;
    pb::write_int64(model, 1, 9); // ir_version = 9
    pb::write_string(model, 2, "AutoSRLNL");
    pb::write_string(model, 3, "1.0.0");
    pb::write_bytes(model, 7, graph);

    // opset_import: domain="", version=18
    std::vector<uint8_t> opset;
    pb::write_string(opset, 1, "");
    pb::write_int64(opset, 2, 18);
    pb::write_bytes(model, 8, opset);

    return model;
}

int main(int argc, char** argv) {
    if (argc < 4) {
        std::fprintf(stderr, "Usage: %s <output.onnx> <width> <height> [strength=0.35]\n", argv[0]);
        return 1;
    }
    std::string out_path = argv[1];
    int64_t w = std::atoll(argv[2]);
    int64_t h = std::atoll(argv[3]);
    float strength = (argc >= 5) ? static_cast<float>(std::atof(argv[4])) : 0.35f;

    auto bytes = build_sr_onnx(w, h, strength);
    std::ofstream f(out_path, std::ios::binary);
    if (!f) {
        std::fprintf(stderr, "Failed to open %s for writing\n", out_path.c_str());
        return 1;
    }
    f.write(reinterpret_cast<const char*>(bytes.data()), static_cast<std::streamsize>(bytes.size()));
    std::printf("Wrote %s (%zu bytes) [%lldx%lld NHWC UINT8, strength=%.2f]\n",
                out_path.c_str(), bytes.size(), w, h, strength);
    return 0;
}
