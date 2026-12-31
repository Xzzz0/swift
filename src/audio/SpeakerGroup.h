#pragma once

#include <QJsonArray>
#include <QObject>
#include <QStringList>

#include <functional>

namespace swift {

class Settings;

/// swift on every speaker at once: the line out and a bluetooth box.
///
/// pipewire's combine sink plays to all of them and holds the faster ones
/// back until the slowest has caught up (bluetooth is a couple of hundred ms
/// behind a cable). only swift is sent to it, so a box that connects and
/// becomes the default output takes nothing away. settings.allSpeakers turns
/// it on, settings.speakerOffsetMs corrects pipewire's estimate.
class SpeakerGroup : public QObject {
    Q_OBJECT

public:
    /// runs a program, its output; ok is false when it failed
    using Run = std::function<QByteArray(const QString &program, const QStringList &arguments, bool *ok)>;

    static constexpr char kSinkName[] = "swift_all_speakers";

    explicit SpeakerGroup(Settings *settings, Run run = {}, QObject *parent = nullptr);
    /// takes the group down: nothing of it outlives swift
    ~SpeakerGroup() override;

    bool isActive() const { return !m_module.isEmpty(); }
    /// how much later than alone the speakers sound now that they wait for
    /// the slowest. asks pipewire, about 10 ms
    int delayMs() const;

public slots:
    /// a speaker arrived or left
    void speakersChanged();

private:
    void follow();
    void start();
    void stop();
    void applyOffset();
    void resetOffsets();
    void moveOwnStreams(const QString &sink);
    QJsonArray list(const QString &what) const;
    QByteArray pactl(const QStringList &arguments, bool *ok = nullptr) const;

    Settings *m_settings;
    Run m_run;
    QString m_module;
    /// card and port of each speaker whose latency offset swift set
    QList<QPair<QString, QString>> m_offsetPorts;
};

} // namespace swift
