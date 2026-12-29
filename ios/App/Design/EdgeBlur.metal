#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

/// 顶边的渐变玻璃：这一点在屏幕上多高，就虚多少。横竖各跑一遍，合起来是一个圆的高斯虚化。
/// `bands` 三个一组：虚化多大、到哪还是满的、到哪没有了（画板上几层叠着的虚化）。
[[ stitchable ]] half4 edgeBlur(float2 position, SwiftUI::Layer layer, float start, float direction, float unit, float strength,
                                float2 axis, device const float *bands, int count) {
    float y = (start + direction * position.y) / unit, square = 0;
    for (int i = 0; i + 2 < count; i += 3) {
        square += clamp((bands[i + 2] - y) / (bands[i + 2] - bands[i + 1]), 0.0, 1.0) * bands[i] * bands[i];
    }
    float sigma = sqrt(square) * unit * strength;
    half4 sum = layer.sample(position);
    if (sigma < 0.1) { return sum; }

    float reach = sigma * 2.5, gap = max(reach / 12, 0.34), total = 1;
    for (float away = gap; away <= reach + 0.01; away += gap) {
        float share = exp(-away * away / (2 * sigma * sigma));
        sum += half(share) * (layer.sample(position + axis * away) + layer.sample(position - axis * away));
        total += 2 * share;
    }
    return sum / half(total);
}
