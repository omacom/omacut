#pragma once

#include <QList>

// What gets exported: an ordered list of clips, each a stretch of one of the
// loaded videos, played back to back. The videos are never modified; a clip's
// in and out are seconds in its source.
namespace edit {

// What of a frame to keep, as fractions of it: spatial cropping, unlike a
// clip's in and out, which cut time. 0, 0, 1, 1 is the whole frame.
struct Crop {
    double x = 0.0;
    double y = 0.0;
    double width = 1.0;
    double height = 1.0;
    // The whole frame, uncropped. Clamping keeps a crop inside 0 and 1, so
    // only a crop of everything can report this.
    bool full() const { return x <= 0.0 && y <= 0.0 && width >= 1.0 && height >= 1.0; }
    bool operator==(const Crop &other) const {
        return x == other.x && y == other.y && width == other.width && height == other.height;
    }
    bool operator!=(const Crop &other) const { return !(*this == other); }
};

struct Clip {
    int source = 0;
    double in = 0.0;
    double out = 0.0;
    Crop crop;

    Clip() = default;
    // A stretch of a source, the whole of its frame unless a crop says otherwise.
    Clip(int source, double in, double out, Crop crop = {})
        : source(source), in(in), out(out), crop(crop) {}

    double length() const { return out - in; }
    bool operator==(const Clip &other) const {
        return source == other.source && in == other.in && out == other.out
            && crop == other.crop;
    }
};
using Clips = QList<Clip>;

constexpr double minimumClip = 0.1;
// The smallest crop, as a fraction of the frame, so a handle can't shrink one
// to nothing.
constexpr double minimumCrop = 0.05;

// A crop brought inside the frame: 0 <= x and x + width <= 1, at least
// minimumCrop wide. A broken number (NaN, from QML arithmetic) is read as the
// whole frame rather than corrupting the clip.
Crop clampCrop(double x, double y, double width, double height);

// A crop in one source's pixels, as the crop filter takes it: whole pixels,
// even sides and even offsets (chroma planes, and libx264), at least 2x2, and
// never reaching past the frame.
struct CropRect {
    int x = 0;
    int y = 0;
    int width = 0;
    int height = 0;
    bool operator==(const CropRect &other) const {
        return x == other.x && y == other.y && width == other.width && height == other.height;
    }
};
CropRect cropPixels(const Crop &crop, int sourceWidth, int sourceHeight);

double duration(const Clips &clips);
// True when next picks up where clip left off in the same source. A millisecond
// covers the float noise of a split. A larger gap is a cut and must stay one.
bool continues(const Clip &clip, const Clip &next);
// Neighbours that carry on where the one before left off in the same source
// and are cropped alike, merged: what an export encodes. A crop that changes
// at a cut is a cut for the encoder too, since concat takes one frame size.
Clips merged(const Clips &clips);
// Nothing cut, added or reordered: all of the first source, as it is.
bool untouched(const Clips &clips, double firstSourceDuration);

}  // namespace edit
