#include "theme.h"

#include <QColor>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QFont>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStandardPaths>
#include <QRegularExpression>
#include <QTextStream>
#include <algorithm>
#include <cmath>
#include <fontconfig/fontconfig.h>

namespace {
const QString kDefaultAccent = QStringLiteral("#FFD60A");
}

Theme::Theme(const QString &directory, QObject *parent, const QString &hyprctl)
    : QObject(parent),
      m_directory(directory.isEmpty() ? QDir::homePath() + "/.local/state/omarchy/current" : directory) {
    // `omarchy display text size` and `omarchy font set` write these; tests
    // keep theirs in the theme directory.
    const QString config = directory.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
                                               : directory;
    m_shellConfig = config + "/omarchy/shell.toml";
    m_fontConfig = config + "/fontconfig/fonts.conf";
    m_fontConfigTime = QFileInfo(m_fontConfig).lastModified();
    m_debounce.setSingleShot(true);
    m_debounce.setInterval(80);
    connect(&m_watcher, &QFileSystemWatcher::directoryChanged, this, [this] { m_debounce.start(); });
    connect(&m_watcher, &QFileSystemWatcher::fileChanged, this, [this] { m_debounce.start(); });
    connect(&m_debounce, &QTimer::timeout, this, &Theme::reload);

    // Corners follow Hyprland's effective rounding, which themes and personal
    // overrides can both set, so ask hyprctl rather than reading its config.
    // Without Hyprland the corners stay sharp, like Omarchy's default.
    m_hyprctl = !hyprctl.isEmpty() ? hyprctl
              : directory.isEmpty() && !qEnvironmentVariableIsEmpty("HYPRLAND_INSTANCE_SIGNATURE")
                  ? QStandardPaths::findExecutable("hyprctl") : QString();
    m_roundingTimeout.setSingleShot(true);
    m_roundingTimeout.setInterval(500);
    connect(&m_roundingTimeout, &QTimer::timeout, &m_roundingProcess, &QProcess::kill);
    connect(&m_roundingProcess, &QProcess::errorOccurred, this, [this] { m_roundingTimeout.stop(); });
    connect(&m_roundingProcess, &QProcess::finished, this, [this](int code, QProcess::ExitStatus status) {
        m_roundingTimeout.stop();
        const auto value = QJsonDocument::fromJson(m_roundingProcess.readAllStandardOutput()).object().value("int");
        if (code != 0 || status != QProcess::NormalExit || !value.isDouble() || value.toInt(-1) < 0)
            return;
        if (value.toInt() != m_radius) {
            m_radius = value.toInt();
            emit changed();
        }
    });
    m_roundingPoll.setInterval(1000);
    connect(&m_roundingPoll, &QTimer::timeout, this, &Theme::refreshRounding);
    if (!m_hyprctl.isEmpty())
        m_roundingPoll.start();
    reload();
}

Theme::~Theme() {
    m_roundingProcess.disconnect(this);
    if (m_roundingProcess.state() != QProcess::NotRunning) {
        m_roundingProcess.kill();
        m_roundingProcess.waitForFinished(1000);
    }
}

void Theme::refreshRounding() {
    if (m_hyprctl.isEmpty() || m_roundingProcess.state() != QProcess::NotRunning)
        return;
    m_roundingProcess.start(m_hyprctl, {"-j", "getoption", "decoration:rounding"});
    m_roundingTimeout.start();
}

// The accent from an Omarchy colors.toml, or the fallback when the file is
// missing or holds no usable accent, which keeps the app working without Omarchy.
QString Theme::readAccent(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly | QIODevice::Text))
        return kDefaultAccent;

    QTextStream in(&file);
    while (!in.atEnd()) {
        const QString line = in.readLine().trimmed();
        if (line.isEmpty() || line.startsWith(QLatin1Char('#')))
            continue;

        const int equals = line.indexOf(QLatin1Char('='));
        if (equals < 0 || line.left(equals).trimmed() != QStringLiteral("accent"))
            continue;

        QString value = line.mid(equals + 1).trimmed();

        // A value can carry a trailing comment. Inside quotes the '#' belongs
        // to the string; outside them it starts one -- except the leading '#'
        // of a bare hex colour, which is the value itself.
        if (value.startsWith(QLatin1Char('"')) || value.startsWith(QLatin1Char('\''))) {
            const QChar quote = value.front();
            const int closing = value.indexOf(quote, 1);
            value = closing > 0 ? value.mid(1, closing - 1) : value.mid(1);
        } else {
            const int comment =
                value.indexOf(QLatin1Char('#'), value.startsWith(QLatin1Char('#')) ? 1 : 0);
            if (comment >= 0)
                value = value.left(comment).trimmed();
        }

        return QColor::fromString(value).isValid() ? value : kDefaultAccent;
    }
    return kDefaultAccent;
}

// Loaded afresh, since Qt's copy of fontconfig's configuration is from launch.
QString Theme::resolveFamily(const QString &family) {
    QString resolved = family;
    FcConfig *config = FcInitLoadConfigAndFonts();
    FcPattern *pattern = FcNameParse(reinterpret_cast<const FcChar8 *>(family.toUtf8().constData()));
    if (config && pattern) {
        FcConfigSubstitute(config, pattern, FcMatchPattern);
        FcDefaultSubstitute(pattern);
        FcResult result;
        if (FcPattern *match = FcFontMatch(config, pattern, &result)) {
            FcChar8 *name = nullptr;
            if (FcPatternGetString(match, FC_FAMILY, 0, &name) == FcResultMatch)
                resolved = QString::fromUtf8(reinterpret_cast<const char *>(name));
            FcPatternDestroy(match);
        }
    }
    if (pattern)
        FcPatternDestroy(pattern);
    if (config)
        FcConfigDestroy(config);
    return resolved;
}

int Theme::readBaseSize(const QString &path) {
    QFile file(path);
    if (!file.open(QIODevice::ReadOnly))
        return 0;
    bool inFont = false;
    static const QRegularExpression section(R"re(^\s*\[([^\]]*)\])re");
    static const QRegularExpression baseSize(R"re(^\s*base-size\s*=\s*([0-9]+))re");
    for (const QString &line : QString::fromUtf8(file.readAll()).split('\n')) {
        if (const auto match = section.match(line); match.hasMatch())
            inFont = match.captured(1).trimmed() == "font";
        else if (const auto match = baseSize.match(line); inFont && match.hasMatch())
            return match.captured(1).toInt();
    }
    return 0;
}

// Black or white, whichever reads on the accent (WCAG relative luminance).
QString Theme::accentForeground() const {
    const QColor c = QColor::fromString(m_accent);
    auto linear = [](double v) { return v <= .04045 ? v / 12.92 : std::pow((v + .055) / 1.055, 2.4); };
    const double luminance = .2126 * linear(c.redF()) + .7152 * linear(c.greenF()) + .0722 * linear(c.blueF());
    return luminance > .179 ? "black" : "white";
}

void Theme::reload() {
    refreshRounding();
    const auto paths = m_watcher.files() + m_watcher.directories();
    if (!paths.isEmpty())
        m_watcher.removePaths(paths);

    // A theme switch replaces symlinks and files, so watch the parents too and
    // re-arm after every change. Watching the nearest existing ancestor means
    // installing Omarchy later works without restarting the app.
    const auto nearest = [](QString path) {
        while (!QFileInfo::exists(path) && path != "/")
            path = QFileInfo(path).absolutePath();
        return path;
    };
    const QString ancestor = nearest(m_directory);
    QStringList candidates{ancestor, QFileInfo(ancestor).absolutePath(), m_directory,
                           m_directory + "/theme", m_directory + "/theme/colors.toml", m_directory + "/theme/shell.toml",
                           nearest(QFileInfo(m_shellConfig).absolutePath()), m_shellConfig,
                           nearest(QFileInfo(m_fontConfig).absolutePath()), m_fontConfig};
    candidates.removeDuplicates();
    for (const auto &path : candidates)
        if (QFileInfo::exists(path))
            m_watcher.addPath(path);

    // omarchy-font-set points monospace at the font picked in Omarchy's menu. Qt's
    // own fontconfig, read at launch, resolves it until fonts.conf changes.
    const QDateTime fontConfigTime = QFileInfo(m_fontConfig).lastModified();
    const QString family = fontConfigTime == m_fontConfigTime ? m_fontFamily : resolveFamily("monospace");
    m_fontConfigTime = fontConfigTime;
    // Anything that sets no font of its own, such as a tooltip first shown after a
    // change, takes the user's font rather than Qt's default.
    if (QGuiApplication::font().family() != family) {
        QFont font(family);
        font.setStyleHint(QFont::Monospace);
        QGuiApplication::setFont(font);
    }
    // The user's text size wins, then the theme's, as the Omarchy shell resolves it.
    int textSize = readBaseSize(m_shellConfig);
    if (textSize <= 0)
        textSize = readBaseSize(m_directory + "/theme/shell.toml");
    // Bounded as Folio bounds it, so a hand-edited size cannot burst the fixed-height bars.
    const qreal textScale = textSize > 0 ? std::clamp(textSize / 12.0, 0.75, 2.0) : 1;

    const auto accent = readAccent(m_directory + "/theme/colors.toml");
    if (accent != m_accent || family != m_fontFamily || textScale != m_textScale) {
        m_accent = accent;
        m_fontFamily = family;
        m_textScale = textScale;
        emit changed();
    }
}
