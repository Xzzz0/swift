#include "app/Settings.h"
#include "audio/SpeakerGroup.h"

#include <QCoreApplication>
#include <QTemporaryDir>
#include <QTest>

using swift::Settings;
using swift::SpeakerGroup;

namespace {

/// pactl and pw-dump as pipewire answers them: a line out and a bluetooth
/// box 189 ms behind it. every call is written down
struct FakePipeWire {
    QStringList calls;
    QString leftoverModule;
    bool loads = true;

    SpeakerGroup::Run run()
    {
        return [this](const QString &program, const QStringList &arguments, bool *ok) {
            calls.append((QStringList{program} + arguments).join(QLatin1Char(' ')));
            *ok = true;
            const QString command = arguments.join(QLatin1Char(' '));
            if (program == QLatin1String("pw-dump")) {
                return dump();
            }
            // as pipewire-pulse lists them; its json leaves the index out
            if (command == QLatin1String("list short modules")) {
                QByteArray modules = "536870912\tmodule-always-sink\t\t\n"
                                     "536870913\tmodule-combine-sink\tsink_name=swift_all_speakers_old latency_compensate=true\t\n";
                if (!leftoverModule.isEmpty()) {
                    modules += leftoverModule.toUtf8()
                        + "\tmodule-combine-sink\tsink_name=swift_all_speakers latency_compensate=true "
                          "sink_properties=device.description=\"Swift (every speaker)\"\t\n";
                }
                return modules;
            }
            if (command == QLatin1String("-f json list sinks")) {
                return QByteArray(R"([
                    {"index":58,"name":"alsa_output.pci.analog-stereo","active_port":"analog-output-lineout",
                     "properties":{"device.name":"alsa_card.pci","device.api":"alsa"}},
                    {"index":97,"name":"bluez_output.68_52.1","active_port":"hifi-output",
                     "properties":{"device.name":"bluez_card.68_52","device.api":"bluez5"}},
                    {"index":99,"name":"swift_all_speakers","active_port":null,"properties":{}}])");
            }
            if (command == QLatin1String("-f json list clients")) {
                return QStringLiteral(R"([
                    {"index":19759,"properties":{"application.process.id":"%1","application.name":"Swift"}},
                    {"index":7852,"properties":{"application.process.id":"1"}}])")
                    .arg(QCoreApplication::applicationPid()).toUtf8();
            }
            // as the alsa plugin makes them: no process id on the stream
            if (command == QLatin1String("-f json list sink-inputs")) {
                return QByteArray(R"([
                    {"index":7,"client":"19759","properties":{"application.name":"Swift","node.name":"Swift"}},
                    {"index":8,"client":"7852","properties":{"application.name":"vesktop"}}])");
            }
            if (command.startsWith(QLatin1String("load-module"))) {
                *ok = loads;
                return loads ? QByteArray("536870916\n") : QByteArray();
            }
            return QByteArray();
        };
    }

    static QByteArray dump()
    {
        return QByteArray(R"([
            {"info":{"props":{"node.name":"output.swift_all_speakers_alsa_output.pci.analog-stereo",
                              "target.object":"alsa_output.pci.analog-stereo"},
                     "params":{"Latency":[{"direction":"Input","maxNs":0}]}}},
            {"info":{"props":{"node.name":"output.swift_all_speakers_bluez_output.68_52.1",
                              "target.object":"bluez_output.68_52.1"},
                     "params":{"Latency":[{"direction":"Input","maxNs":188999999}]}}},
            {"info":{"props":{"node.name":"vesktop"},
                     "params":{"Latency":[{"direction":"Input","maxNs":900000000}]}}}])");
    }

    bool called(const QString &call) const { return calls.contains(call); }
};

} // namespace

class SpeakersTest : public QObject {
    Q_OBJECT

private slots:
    void everySpeakerPlaysSwiftAndNothingStaysBehind()
    {
        QTemporaryDir directory;
        Settings settings(directory.filePath(QStringLiteral("swift.conf")));
        FakePipeWire pipewire;
        {
            SpeakerGroup speakers(&settings, pipewire.run());
            QVERIFY(!speakers.isActive());
            QVERIFY(pipewire.calls.isEmpty());

            settings.setAllSpeakers(true);
            QVERIFY(speakers.isActive());
            QVERIFY(pipewire.called(QStringLiteral(
                "pactl load-module module-combine-sink sink_name=swift_all_speakers latency_compensate=true "
                "sink_properties=device.description=\"Swift (every speaker)\"")));
            // swift's own stream, nobody else's
            QVERIFY(pipewire.called(QStringLiteral("pactl move-sink-input 7 swift_all_speakers")));
            QVERIFY(!pipewire.called(QStringLiteral("pactl move-sink-input 8 swift_all_speakers")));
            QCOMPARE(qgetenv("PIPEWIRE_NODE"), QByteArray("swift_all_speakers"));
            // the cable waits as long as the box is behind it
            QCOMPARE(speakers.delayMs(), 189);

            pipewire.calls.clear();
            settings.setAllSpeakers(false);
            QVERIFY(!speakers.isActive());
            QVERIFY(pipewire.called(QStringLiteral("pactl move-sink-input 7 @DEFAULT_SINK@")));
            QVERIFY(pipewire.called(QStringLiteral("pactl unload-module 536870916")));
            QVERIFY(!qEnvironmentVariableIsSet("PIPEWIRE_NODE"));
            QCOMPARE(speakers.delayMs(), 0);

            settings.setAllSpeakers(true);
            pipewire.calls.clear();
        }
        // quitting takes it down too
        QVERIFY(pipewire.called(QStringLiteral("pactl unload-module 536870916")));
    }

    void theOffsetHoldsBackTheSpeakersItShould()
    {
        QTemporaryDir directory;
        Settings settings(directory.filePath(QStringLiteral("swift.conf")));
        settings.setAllSpeakers(true);
        FakePipeWire pipewire;
        SpeakerGroup speakers(&settings, pipewire.run());
        // wired later: the box counts as slower than it says
        settings.setSpeakerOffsetMs(40);
        QVERIFY(pipewire.called(QStringLiteral("pactl set-port-latency-offset bluez_card.68_52 hifi-output 40000")));
        QVERIFY(pipewire.called(QStringLiteral("pactl set-port-latency-offset alsa_card.pci analog-output-lineout 0")));
        // wired earlier: the cable counts as slower
        settings.setSpeakerOffsetMs(-25);
        QVERIFY(pipewire.called(QStringLiteral("pactl set-port-latency-offset bluez_card.68_52 hifi-output 0")));
        QVERIFY(pipewire.called(QStringLiteral("pactl set-port-latency-offset alsa_card.pci analog-output-lineout 25000")));
        // the group's own sink has no port to offset
        QVERIFY(std::none_of(pipewire.calls.cbegin(), pipewire.calls.cend(), [](const QString &call) {
            return call.contains(QLatin1String("swift_all_speakers")) && call.contains(QLatin1String("offset"));
        }));

        pipewire.calls.clear();
        settings.setAllSpeakers(false);
        QVERIFY(pipewire.called(QStringLiteral("pactl set-port-latency-offset bluez_card.68_52 hifi-output 0")));
        QVERIFY(pipewire.called(QStringLiteral("pactl set-port-latency-offset alsa_card.pci analog-output-lineout 0")));
    }

    void aGroupLeftBehindIsTakenOverNotDoubled()
    {
        QTemporaryDir directory;
        Settings settings(directory.filePath(QStringLiteral("swift.conf")));
        settings.setAllSpeakers(true);
        FakePipeWire pipewire;
        pipewire.leftoverModule = QStringLiteral("42");
        SpeakerGroup speakers(&settings, pipewire.run());
        QVERIFY(speakers.isActive());
        QVERIFY(std::none_of(pipewire.calls.cbegin(), pipewire.calls.cend(),
                             [](const QString &call) { return call.contains(QLatin1String("load-module")); }));
        settings.setAllSpeakers(false);
        QVERIFY(pipewire.called(QStringLiteral("pactl unload-module 42")));
    }

    void withoutPipeWireItStaysOff()
    {
        QTemporaryDir directory;
        Settings settings(directory.filePath(QStringLiteral("swift.conf")));
        FakePipeWire pipewire;
        pipewire.loads = false;
        SpeakerGroup speakers(&settings, pipewire.run());
        settings.setAllSpeakers(true);
        QVERIFY(!speakers.isActive());
        QVERIFY(!pipewire.called(QStringLiteral("pactl move-sink-input 7 swift_all_speakers")));
        QCOMPARE(speakers.delayMs(), 0);
    }
};

QTEST_GUILESS_MAIN(SpeakersTest)
#include "tst_speakers.moc"
