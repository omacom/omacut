#pragma once

#include <QDateTime>
#include <QFileSystemWatcher>
#include <QObject>
#include <QProcess>
#include <QTimer>

// Follows the Omarchy accent, font and text size live, hands QML a readable
// color to put on the accent, and tracks Hyprland's window rounding as radius.
class Theme : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString accent READ accent NOTIFY changed)
    Q_PROPERTY(QString accentForeground READ accentForeground NOTIFY changed)
    Q_PROPERTY(int radius READ radius NOTIFY changed)
    Q_PROPERTY(QString fontFamily READ fontFamily NOTIFY changed)
    // Omarchy's text size over its default, 12px, which every size in the QML is drawn at.
    Q_PROPERTY(qreal textScale READ textScale NOTIFY changed)

public:
    explicit Theme(const QString &currentDirectory = {}, QObject *parent = nullptr, const QString &hyprctl = {});
    ~Theme() override;

    QString accent() const { return m_accent; }
    QString accentForeground() const;
    int radius() const { return m_radius; }
    QString fontFamily() const { return m_fontFamily; }
    qreal textScale() const { return m_textScale; }

    static QString readAccent(const QString &path);
    // `base-size` under `[font]` in a shell.toml, or 0 when it isn't set.
    static int readBaseSize(const QString &path);
    // The family fontconfig gives `family`, which may be an alias like monospace.
    static QString resolveFamily(const QString &family);

signals:
    void changed();

private:
    void reload();
    void refreshRounding();

    QString m_directory;
    QString m_shellConfig;
    QString m_fontConfig;
    QDateTime m_fontConfigTime;
    QString m_accent = "#FFD60A";
    QString m_fontFamily = "monospace";
    qreal m_textScale = 1;
    QFileSystemWatcher m_watcher;
    QTimer m_debounce;
    QString m_hyprctl;
    int m_radius = 0;
    QProcess m_roundingProcess;
    QTimer m_roundingPoll, m_roundingTimeout;
};
