#version 440
// the song popup's shape. it arrives as a circle holding the cover, rolling
// in over the screen's edge, then pulls open leftwards into the whole pill,
// the cover riding its left end and the rest unrolling behind it; it leaves
// the same way round. the edges come from the popup, which moves them; the
// shape is cut from a distance field, so its edge stays smooth at any size.

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 itemSize;
    // the shape's edges, in points from the item's left
    float shapeLeft;
    float shapeRight;
    // where the card sits, whose content the shape's left edge carries
    float cardLeft;
    float cardWidth;
    float rightRadius;
};

layout(binding = 1) uniform sampler2D source;

void main()
{
    float h = itemSize.y;
    float w = shapeRight - shapeLeft;
    // how far the circle has opened into the card's pill
    float open = clamp((w - h) / max(cardWidth - h, 1.0), 0.0, 1.0);

    vec2 px = qt_TexCoord0 * itemSize;
    vec2 p = px - vec2((shapeLeft + shapeRight) * 0.5, h * 0.5);
    float radius = p.x < 0.0 ? h * 0.5 : mix(h * 0.5, rightRadius, open);
    vec2 q = abs(p) - vec2(w, h) * 0.5 + radius;
    float distance = min(max(q.x, q.y), 0.0) + length(max(q, 0.0)) - radius;
    float mask = clamp(0.5 - distance, 0.0, 1.0);

    // the card's content hangs from the shape's left end. it is read only
    // within the card: when the spring opens the shape wider than the card,
    // the card's last column carries on, where the window's clear strip
    // beside it showed through the pill's end
    float x = clamp(cardLeft + px.x - shapeLeft, cardLeft + 0.5, cardLeft + cardWidth - 0.5);
    vec2 uv = vec2(x / itemSize.x, qt_TexCoord0.y);
    fragColor = texture(source, uv) * mask * qt_Opacity;
}
