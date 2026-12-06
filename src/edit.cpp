#include "edit.h"

#include <algorithm>
#include <cmath>

namespace edit {

namespace {
// QML can hand over a NaN (a division by a zero-sized stage); the crop is
// still a rectangle then, so a broken number reads as the whole frame.
double finiteOr(double value, double fallback) {
    return std::isfinite(value) ? value : fallback;
}
// Rounded down to an even number, which chroma and libx264 both need.
int evenFloor(double value) {
    return int(std::floor(value)) & ~1;
}
}  // namespace

Crop clampCrop(double x, double y, double width, double height) {
    Crop crop;
    crop.width = std::clamp(finiteOr(width, 1.0), minimumCrop, 1.0);
    crop.height = std::clamp(finiteOr(height, 1.0), minimumCrop, 1.0);
    crop.x = std::clamp(finiteOr(x, 0.0), 0.0, 1.0 - crop.width);
    crop.y = std::clamp(finiteOr(y, 0.0), 0.0, 1.0 - crop.height);
    return crop;
}

CropRect cropPixels(const Crop &crop, int sourceWidth, int sourceHeight) {
    const int srcWidth = std::max(sourceWidth, 2);
    const int srcHeight = std::max(sourceHeight, 2);
    // Rounded down to even, never up: an odd frame keeps the pixels inside it.
    const auto side = [](double fraction, int total) {
        return std::clamp(evenFloor(fraction * total), 2, std::max(total & ~1, 2));
    };
    // Even too, and as close to the asked-for edge as a whole crop allows.
    const auto offset = [](double fraction, int total, int length) {
        return std::clamp(evenFloor(fraction * total), 0, std::max((total - length) & ~1, 0));
    };
    CropRect rect;
    rect.width = side(crop.width, srcWidth);
    rect.height = side(crop.height, srcHeight);
    rect.x = offset(crop.x, srcWidth, rect.width);
    rect.y = offset(crop.y, srcHeight, rect.height);
    return rect;
}

double duration(const Clips &clips) {
    double total = 0.0;
    for (const Clip &clip : clips)
        total += clip.length();
    return total;
}

bool continues(const Clip &clip, const Clip &next) {
    return clip.source == next.source && std::abs(clip.out - next.in) <= 0.001;
}

Clips merged(const Clips &clips) {
    Clips result;
    for (const Clip &clip : clips) {
        if (!result.isEmpty() && continues(result.last(), clip)
            && result.last().crop == clip.crop)
            result.last().out = clip.out;
        else
            result.append(clip);
    }
    return result;
}

bool untouched(const Clips &clips, double firstSourceDuration) {
    return merged(clips) == Clips{{0, 0.0, firstSourceDuration}};
}

}  // namespace edit
