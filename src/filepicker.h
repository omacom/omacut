#pragma once

#include <QList>
#include <QObject>
#include <QUrl>

class FilePicker : public QObject {
    Q_OBJECT

public:
    explicit FilePicker(QObject *parent = nullptr) : QObject(parent) {}
    virtual ~FilePicker() = default;

    virtual void openVideo() = 0;
    // scaleHeights are the downscale choices to offer besides "Original"
    // (e.g. {1080, 720}), matched by min(width, height) of the source.
    // fastCutAvailable offers an opt-in no-reencode stream copy when the edit
    // is a compatible single trim.
    virtual void exportVideo(const QUrl &suggestedUrl, const QList<int> &scaleHeights,
                             bool fastCutAvailable = false) = 0;

signals:
    void openSelected(const QUrl &url);
    // scaleHeight is 0 for "Original", otherwise the chosen short-side size.
    // fastCut is true only when the user explicitly chose stream-copy export.
    void exportSelected(const QUrl &url, int scaleHeight, bool fastCut = false);
    void failed(const QString &message);
};
