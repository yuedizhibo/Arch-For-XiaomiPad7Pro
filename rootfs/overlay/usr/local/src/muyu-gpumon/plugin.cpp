// SPDX-License-Identifier: LGPL-2.0-or-later
// GPU sensors for Qualcomm Adreno (msm driver). KDE's own plugin only knows AMD, Intel and NVIDIA; the sensor names are the same.
#include <KLocalizedString>
#include <KPluginFactory>
#include <QDir>
#include <QFile>
#include <QProcess>
#include <systemstats/SensorContainer.h>
#include <systemstats/SensorObject.h>
#include <systemstats/SensorPlugin.h>
#include <systemstats/SensorProperty.h>
using namespace KSysGuard;
using namespace Qt::StringLiterals;
#define T(s) i18ndc("ksystemstats_plugins", "@title", s)

static QByteArray slurp(const QString &p) { QFile f(p); return f.open(QIODevice::ReadOnly) ? f.readAll().trimmed() : QByteArray(); }
static double memTotal()
{
    for (const auto &l : slurp(u"/proc/meminfo"_s).split('\n')) if (l.startsWith("MemTotal:")) return l.simplified().split(' ').value(1).toDouble() * 1024;
    return 0;
}

class MsmGpu : public SensorPlugin
{
    Q_OBJECT
public:
    MsmGpu(QObject *parent, const QVariantList &args) : SensorPlugin(parent, args)
    {
        const auto dev = QDir(u"/sys/class/devfreq"_s).entryList({u"*.gpu"_s}, QDir::Dirs | QDir::System | QDir::NoDotAndDotDot);
        if (dev.isEmpty() || !QFile::exists(u"/sys/module/msm"_s) && !QFile::exists(u"/sys/bus/platform/drivers/adreno"_s)) return;
        m_freqPath = u"/sys/class/devfreq/"_s + dev.first();
        for (const auto &z : QDir(u"/sys/class/thermal"_s).entryList({u"thermal_zone*"_s})) if (slurp(u"/sys/class/thermal/"_s + z + u"/type"_s).startsWith("gpu")) { m_tempPath = u"/sys/class/thermal/"_s + z + u"/temp"_s; break; }
        const QString name = slurp(m_freqPath + u"/device/of_node/compatible"_s).contains("43030b00") ? u"Qualcomm Adreno 735"_s : u"Qualcomm Adreno"_s;
        auto c = new SensorContainer(u"gpu"_s, T("GPU"), this);
        m_gpu = new SensorObject(u"gpu1"_s, name, c); m_all = new SensorObject(u"all"_s, T("All GPUs"), c);
        auto n = new SensorProperty(u"name"_s, T("Name"), name, m_gpu); n->setVariantType(QVariant::String);
        for (auto o : {m_gpu, m_all}) {
            const bool a = o == m_all; const double mt = memTotal();
            auto u = add(o, u"usage"_s, a ? T("All GPUs Usage") : T("Usage"), UnitPercent, 100); u->setShortName(T("Usage")); m_usage << u;
            auto t = add(o, u"totalVram"_s, a ? T("All GPUs Total Memory") : T("Total Video Memory"), UnitByte, 0); t->setShortName(T("Total")); t->setValue(mt);
            auto m = add(o, u"usedVram"_s, a ? T("All GPUs Used Memory") : T("Video Memory Used"), UnitByte, mt); m->setShortName(T("Used")); m_mem << m;
            if (!a) for (auto p : {u, t, m}) p->setPrefix(name);
        }
        m_freq = add(m_gpu, u"coreFrequency"_s, T("Frequency"), UnitMegaHertz, slurp(m_freqPath + u"/max_freq"_s).toDouble() / 1e6); m_freq->setPrefix(name);
        if (!m_tempPath.isEmpty()) { m_temp = add(m_gpu, u"temperature"_s, T("Temperature"), UnitCelsius, 100); m_temp->setPrefix(name); }
        connect(&m_helper, &QProcess::readyReadStandardOutput, this, [this] {
            while (m_helper.canReadLine()) {
                const auto v = m_helper.readLine().simplified().split(' '); if (v.size() != 2) continue;
                for (auto p : std::as_const(m_usage)) p->setValue(v[0].toDouble() / 10);
                for (auto p : std::as_const(m_mem)) p->setValue(v[1].toDouble());
            }
        });
    }
    ~MsmGpu() override { stop(); }
    QString providerName() const override { return u"gpu_msm"_s; }
    void update() override
    {
        if (!m_gpu) return;
        bool want = false; for (auto p : m_usage + m_mem) want |= p->isSubscribed();
        if (want && m_helper.state() == QProcess::NotRunning && m_tries < 5) { m_tries++; m_helper.start(u"/usr/lib/ksystemstats_msm_helper"_s, QStringList()); }
        else if (!want && m_helper.state() != QProcess::NotRunning) { stop(); m_tries = 0; }
        if (m_freq->isSubscribed()) m_freq->setValue(slurp(m_freqPath + u"/cur_freq"_s).toDouble() / 1e6);
        if (m_temp && m_temp->isSubscribed()) m_temp->setValue(slurp(m_tempPath).toDouble() / 1000);
    }
private:
    static SensorProperty *add(SensorObject *o, const QString &id, const QString &name, Unit unit, double max)
    {
        auto p = new SensorProperty(id, name, 0.0, o); p->setUnit(unit); p->setVariantType(QVariant::Double); p->setMin(0); if (max > 0) p->setMax(max); return p;
    }
    void stop() { if (m_helper.state() != QProcess::NotRunning) { m_helper.kill(); m_helper.waitForFinished(500); } }
    QString m_freqPath, m_tempPath; SensorObject *m_gpu = nullptr, *m_all = nullptr; QList<SensorProperty *> m_usage, m_mem; SensorProperty *m_freq = nullptr, *m_temp = nullptr; QProcess m_helper; int m_tries = 0;
};
K_PLUGIN_CLASS_WITH_JSON(MsmGpu, "metadata.json")
#include "plugin.moc"
