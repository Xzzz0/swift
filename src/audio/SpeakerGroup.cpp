#include "audio/SpeakerGroup.h"

#include "app/ErrorCenter.h"
#include "app/Settings.h"

#include <QCoreApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLoggingCategory>
#include <QProcess>
#include <QSet>

#include <algorithm>
#include <cmath>

namespace swift {

Q_LOGGING_CATEGORY(lcSpeakers, "swift.speakers")

namespace {

QByteArray runProgram(const QString &program, const QStringList &arguments, bool *ok)
{
    QProcess process;
    process.start(program, arguments);
    const bool finished = process.waitForFinished(3000);
    *ok = finished && process.exitStatus() == QProcess::NormalExit && process.exitCode() == 0;
    if (!*ok) {
        qCWarning(lcSpeakers).noquote() << program << arguments.join(QLatin1Char(' ')) << "failed:"
                                        << (process.errorString() + QLatin1Char(' ')
                                            + QString::fromUtf8(process.readAllStandardError()).trimmed());
    }
    return process.readAllStandardOutput();
}

QString sinkName()
{
    return QString::fromLatin1(SpeakerGroup::kSinkName);
}

/// pactl and pw-dump give an index as a number
QString index(const QJsonObject &object)
{
    return QString::number(object.value(QStringLiteral("index")).toInteger());
}

} // namespace

SpeakerGroup::SpeakerGroup(Settings *settings, Run run, QObject *parent)
    : QObject(parent)
    , m_settings(settings)
    , m_run(run ? std::move(run) : Run(&runProgram))
{
    connect(m_settings, &Settings::allSpeakersChanged, this, &SpeakerGroup::follow);
    connect(m_settings, &Settings::speakerOffsetMsChanged, this, [this] {
        if (isActive()) {
            applyOffset();
        }
    });
    follow();
}

SpeakerGroup::~SpeakerGroup()
{
    if (isActive()) {
        stop();
    }
}

void SpeakerGroup::speakersChanged()
{
    // a box that connects later is given the offset too
    if (isActive()) {
        applyOffset();
    }
}

void SpeakerGroup::follow()
{
    if (m_settings->allSpeakers() && !isActive()) {
        start();
    } else if (!m_settings->allSpeakers() && isActive()) {
        stop();
    }
}

void SpeakerGroup::start()
{
    // left behind by a swift that did not get to take it down. pactl's json
    // has no module index, its short list does: index, name, arguments
    bool listed = false;
    const QString modules = QString::fromUtf8(
        pactl({QStringLiteral("list"), QStringLiteral("short"), QStringLiteral("modules")}, &listed));
    for (const QString &line : modules.split(QLatin1Char('\n'))) {
        const QStringList fields = line.split(QLatin1Char('\t'));
        if (listed && fields.size() >= 3 && fields[1] == QLatin1String("module-combine-sink")
            && fields[2].contains(QStringLiteral("sink_name=") + sinkName() + QLatin1Char(' '))) {
            m_module = fields[0];
        }
    }
    if (m_module.isEmpty()) {
        bool ok = false;
        // latency_compensate: the cable waits for the bluetooth box
        const QByteArray loaded = pactl({QStringLiteral("load-module"), QStringLiteral("module-combine-sink"),
                                         QStringLiteral("sink_name=") + sinkName(),
                                         QStringLiteral("latency_compensate=true"),
                                         QStringLiteral("sink_properties=device.description=\"Swift (every speaker)\"")},
                                        &ok);
        m_module = QString::fromUtf8(loaded).trimmed();
        if (!ok || m_module.isEmpty()) {
            m_module.clear();
            if (auto *errors = ErrorCenter::instance()) {
                errors->show(tr("Swift could not play on every speaker at once. It needs PipeWire with pactl."));
            }
            return;
        }
    }
    qCInfo(lcSpeakers).noquote() << "playing on every speaker, module" << m_module;
    // the streams swift opens from now on go there, those it has are moved.
    // shortcut: setenv races a getenv on a thread opening a stream right then; harmless unless toggled mid-open
    qputenv("PIPEWIRE_NODE", kSinkName);
    moveOwnStreams(sinkName());
    applyOffset();
}

void SpeakerGroup::stop()
{
    qunsetenv("PIPEWIRE_NODE");
    // to the default again, which leaves them following it as before
    moveOwnStreams(QStringLiteral("@DEFAULT_SINK@"));
    resetOffsets();
    pactl({QStringLiteral("unload-module"), m_module});
    qCInfo(lcSpeakers).noquote() << "back to one speaker";
    m_module.clear();
}

void SpeakerGroup::applyOffset()
{
    // pipewire's estimate of a speaker's latency is raised by its port's
    // offset, and the combine sink holds the others back by as much more:
    // later wired speakers are a slower bluetooth box, earlier ones slower wires
    const int offsetMs = m_settings->speakerOffsetMs();
    for (const QJsonValue &value : list(QStringLiteral("sinks"))) {
        const QJsonObject sink = value.toObject();
        const QJsonObject properties = sink.value(QStringLiteral("properties")).toObject();
        const QString card = properties.value(QStringLiteral("device.name")).toString();
        const QString port = sink.value(QStringLiteral("active_port")).toString();
        if (sink.value(QStringLiteral("name")).toString() == sinkName() || card.isEmpty() || port.isEmpty()) {
            continue;
        }
        const bool bluetooth = properties.value(QStringLiteral("device.api")).toString() == QLatin1String("bluez5");
        const int ms = bluetooth ? std::max(offsetMs, 0) : std::max(-offsetMs, 0);
        pactl({QStringLiteral("set-port-latency-offset"), card, port, QString::number(qint64(ms) * 1000)});
        if (!m_offsetPorts.contains(qMakePair(card, port))) {
            m_offsetPorts.append(qMakePair(card, port));
        }
    }
}

void SpeakerGroup::resetOffsets()
{
    // shortcut: back to 0, not to an offset set by hand before; nobody had one
    for (const auto &[card, port] : std::as_const(m_offsetPorts)) {
        pactl({QStringLiteral("set-port-latency-offset"), card, port, QStringLiteral("0")});
    }
    m_offsetPorts.clear();
}

void SpeakerGroup::moveOwnStreams(const QString &sink)
{
    // a stream through the alsa plugin carries no process id of its own
    // (PIPEWIRE_ALSA names it), the client it belongs to does
    const QString pid = QString::number(QCoreApplication::applicationPid());
    QSet<qint64> ownClients;
    for (const QJsonValue &value : list(QStringLiteral("clients"))) {
        const QJsonObject client = value.toObject();
        if (client.value(QStringLiteral("properties")).toObject().value(QStringLiteral("application.process.id")).toString() == pid) {
            ownClients.insert(client.value(QStringLiteral("index")).toVariant().toLongLong());
        }
    }
    for (const QJsonValue &value : list(QStringLiteral("sink-inputs"))) {
        const QJsonObject input = value.toObject();
        // a number as text there
        if (ownClients.contains(input.value(QStringLiteral("client")).toVariant().toLongLong())) {
            pactl({QStringLiteral("move-sink-input"), index(input), sink});
        }
    }
}

int SpeakerGroup::delayMs() const
{
    if (!isActive()) {
        return 0;
    }
    bool ok = false;
    const QJsonArray objects = QJsonDocument::fromJson(m_run(QStringLiteral("pw-dump"), {}, &ok)).array();
    // each speaker is fed by a stream of the combine sink's, which reports the
    // latency of the speaker behind it. all are held back to the slowest
    const QString prefix = QStringLiteral("output.") + sinkName() + QLatin1Char('_');
    double slowest = 0;
    double wired = -1;
    for (const QJsonValue &value : objects) {
        const QJsonObject info = value.toObject().value(QStringLiteral("info")).toObject();
        const QJsonObject props = info.value(QStringLiteral("props")).toObject();
        if (!props.value(QStringLiteral("node.name")).toString().startsWith(prefix)) {
            continue;
        }
        double latencyNs = 0;
        for (const QJsonValue &latency : info.value(QStringLiteral("params")).toObject().value(QStringLiteral("Latency")).toArray()) {
            const QJsonObject entry = latency.toObject();
            if (entry.value(QStringLiteral("direction")).toString() == QLatin1String("Input")) {
                latencyNs = std::max(latencyNs, entry.value(QStringLiteral("maxNs")).toDouble());
            }
        }
        slowest = std::max(slowest, latencyNs);
        if (!props.value(QStringLiteral("target.object")).toString().startsWith(QStringLiteral("bluez_"))) {
            wired = std::max(wired, latencyNs);
        }
    }
    // the wired speakers are the ones a start was timed on
    return wired < 0 ? 0 : int(std::lround((slowest - wired) / 1e6));
}

QJsonArray SpeakerGroup::list(const QString &what) const
{
    bool ok = false;
    const QByteArray json = pactl({QStringLiteral("-f"), QStringLiteral("json"), QStringLiteral("list"), what}, &ok);
    return ok ? QJsonDocument::fromJson(json).array() : QJsonArray();
}

QByteArray SpeakerGroup::pactl(const QStringList &arguments, bool *ok) const
{
    bool succeeded = false;
    const QByteArray output = m_run(QStringLiteral("pactl"), arguments, &succeeded);
    if (ok) {
        *ok = succeeded;
    }
    return output;
}

} // namespace swift
