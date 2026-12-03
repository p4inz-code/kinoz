// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Atharva Patil, P4inz Interactive Labs. Free software: see LICENSE and ADDITIONAL_TERMS.md (the credit must be kept).
#include "core/Doctor.h"
#include "core/Log.h"
#include "core/Paths.h"
#include "core/Updater.h"
#include <QDateTime>
#include <QElapsedTimer>
#include <QJsonArray>
#include <QRandomGenerator>
#include <QSet>
#include <functional>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QLocale>
#include <QProcess>
#include <QProcessEnvironment>
#include <QSaveFile>
#include <QCoreApplication>
#include <QTemporaryDir>
#include <QSslSocket>
#include <QStorageInfo>
#include <QTcpSocket>
#include <QTextStream>
#include <mpv/client.h>
#ifdef Q_OS_WIN
#include <windows.h>
#endif

namespace Doctor {
namespace {
bool validJson(const QString& path, bool* exists = nullptr) {
    QFile f(path);
    if (exists) *exists = f.exists();
    if (!f.open(QIODevice::ReadOnly)) return false;
    return QJsonDocument::fromJson(f.readAll()).isObject();
}
qint64 dirSize(const QString& dir, const QStringList& filters = {}) {
    qint64 n = 0;
    QDirIterator it(dir, filters, QDir::Files, QDirIterator::Subdirectories);
    while (it.hasNext()) { it.next(); n += it.fileInfo().size(); }
    return n;
}
QString sizeText(qint64 b) { return QLocale().formattedDataSize(b, 1); }

// Does what kinoz remembers make sense together, and does it still match the disk? Plain words, a fix only where it is safe.
bool looksLocalPath(const QString& p) { return !p.isEmpty() && !p.startsWith(QLatin1String("//")) && !p.startsWith(QLatin1String("\\\\")) && (p.contains(QLatin1Char('/')) || p.contains(QLatin1Char('\\'))); }
bool pathGone(const QString& p, bool isDir) {
    if (isDir ? QDir(p).exists() : QFileInfo::exists(p)) return false;
    return QFileInfo(p).dir().exists();                                // the folder around it is there, so it was really moved or deleted
}
int countMissingKeys(const QString& file, QStringList* firstFew = nullptr) {
    QFile f(file);
    if (!f.open(QIODevice::ReadOnly)) return 0;
    const QJsonObject o = QJsonDocument::fromJson(f.readAll()).object();
    int n = 0, looked = 0;
    for (auto it = o.begin(); it != o.end() && looked < 600; ++it) {
        if (!looksLocalPath(it.key())) continue;
        ++looked;
        if (pathGone(it.key(), false)) { ++n; if (firstFew && firstFew->size() < 3) firstFew->append(QFileInfo(it.key()).suffix()); }
    }
    return n;
}

void logicChecks(const QString& dataDir, QVector<Check>& out) {
    auto add = [&](const QString& n, const QString& d, int st, bool fixable = false, const QString& fix = {}) { out.push_back({n, d, st, fixable, fix}); };
    QFile sf(dataDir + "/settings.json");
    if (!sf.exists()) return;                                          // a fresh install has nothing to compare yet
    QJsonObject s; if (sf.open(QIODevice::ReadOnly)) s = QJsonDocument::fromJson(sf.readAll()).object();
    sf.close();
    auto flag = [&](const char* k, bool def) { return s.contains(QLatin1String(k)) ? s.value(QLatin1String(k)).toBool(def) : def; };
    auto num = [&](const char* k, double def) { return s.contains(QLatin1String(k)) ? s.value(QLatin1String(k)).toDouble(def) : def; };

    // settings that cancel each other
    if (flag("rememberMute", true) && flag("forgetOnExit", false))
        add(QObject::tr("Remember mute"), QObject::tr("it is forgotten at every close, because Clean identity on close is on. Turn one of them off"), 1);
    else if (!flag("rememberMute", true) && s.contains(QLatin1String("muted")))
        add(QObject::tr("Remember mute"), QObject::tr("an old saved mute is lying around while the switch is off"), 1, true, "dropMute");
    else add(QObject::tr("Remember mute"), QObject::tr("works as set"), 0);
    if (flag("resume", true) && flag("privateMode", false)) add(QObject::tr("Resume points"), QObject::tr("not saved: Private mode is on. Turn it off to continue where you left off"), 1);
    const double vol = num("volume", 80);
    if (vol < 3) add(QObject::tr("Volume"), QObject::tr("saved at %1, so sound is nearly silent even though nothing is muted").arg(int(vol)), 1, true, "setVolume");
    const bool safeLike = num("decode", 0) == 2 && !flag("glass", true) && flag("fsSafe", false);
    if (flag("safeActive", false)) add(QObject::tr("Safe mode"), QObject::tr("on after crashes; your normal settings return by themselves after three clean runs"), 0);
    else if (safeLike && num("crashStreak", 0) < 1) add(QObject::tr("Safe mode"), QObject::tr("software decoding, no glass and safe fullscreen are on although nothing crashed lately; they may be left over from an old safe mode"), 1, true, "restoreNormal");

    // what is remembered versus what is on the disk
    {
        int gone = 0;
        QStringList paths;
        for (const auto& v : s.value("recentFolders").toArray()) { const QString p = v.toObject().value("p").toString(); if (looksLocalPath(p)) paths << p; }
        for (const char* k : {"lastFolder", "pickerLast"}) { const QString p = s.value(QLatin1String(k)).toString(); if (looksLocalPath(p)) paths << p; }
        for (const QString& p : paths) if (pathGone(p, true)) ++gone;
        if (gone) add(QObject::tr("Saved folders"), QObject::tr("%1 remembered folder(s) no longer exist (drive unplugged or folder moved)").arg(gone), 1, true, "dropMissingFolders");
        else add(QObject::tr("Saved folders"), QObject::tr("all still there"), 0);
#ifdef Q_OS_WIN                                                         // the keys are lower-cased paths: only reliable where file names ignore case
        const int rm = countMissingKeys(dataDir + "/resume.json");
        if (rm > 0) add(QObject::tr("Resume points"), QObject::tr("%1 belong to files that no longer exist").arg(rm), 1, true, "dropMissingResume");
#endif
    }
    {
        QFile kf(dataDir + "/keymap.json");
        if (kf.exists()) {
            const bool ok = kf.open(QIODevice::ReadOnly) && QJsonDocument::fromJson(kf.readAll()).isObject();
            add(QObject::tr("Shortcuts file"), ok ? QObject::tr("readable") : QObject::tr("damaged, so the default shortcuts are used (Settings → Shortcuts → Reset)"), ok ? 0 : 1);
        }
    }
    // time-based logic
    {
        const qint64 now = QDateTime::currentSecsSinceEpoch();
        const qint64 last = qint64(num("lastUpdateCheck", 0));
        if (last > now + 3600) add(QObject::tr("Update clock"), QObject::tr("the last update check is dated in the future (the clock was set back)"), 1, true, "clearClock");
        const QString skipped = s.value("skippedVersion").toString();
        if (!skipped.isEmpty() && !Updater::isNewer(skipped, QStringLiteral(APP_VERSION))) add(QObject::tr("Skipped version"), QObject::tr("%1 is skipped but is not newer than the installed version").arg(skipped), 1, true, "clearSkipped");
        if (num("updateAttempts", 0) > 0 && !QFile::exists(dataDir + "/tmp/update/pending.json")) add(QObject::tr("Update attempts"), QObject::tr("a counter is stuck without an update waiting"), 1, true, "clearUpdate");
    }
    // does the data folder really save? write, read back, compare
    {
        QElapsedTimer t; t.start();
        const QString probe = dataDir + QStringLiteral("/.probe-%1").arg(QRandomGenerator::global()->generate(), 0, 16);
        const QByteArray payload = QByteArray::number(QRandomGenerator::global()->generate64());
        QString err;
        {
            QSaveFile w(probe);
            if (!w.open(QIODevice::WriteOnly)) err = w.errorString();
            else { w.write(payload); if (!w.commit()) err = w.errorString(); }
        }
        if (err.isEmpty()) { QFile r(probe); if (!r.open(QIODevice::ReadOnly) || r.readAll() != payload) err = QObject::tr("what was written did not read back the same"); }
        QFile::remove(probe);
        const qint64 ms = t.elapsed();
        if (!err.isEmpty()) add(QObject::tr("Saving"), QObject::tr("the data folder does not save reliably: %1").arg(err), 2);
        else if (ms > 800) add(QObject::tr("Saving"), QObject::tr("works, but slowly (%1 ms): a synced or network folder can delay changes").arg(ms), 1);
        else add(QObject::tr("Saving"), QObject::tr("writes and reads back correctly (%1 ms)").arg(ms), 0);
    }
}

// Starts the engine without a window or sound, reads its version, shuts it down. Proves libmpv loads and initialises.
Check engineCheck() {
    Check c; c.name = QObject::tr("Playback engine");
    mpv_handle* h = mpv_create();
    if (!h) { c.state = 2; c.detail = QObject::tr("couldn't be created"); return c; }
    mpv_set_option_string(h, "vo", "null"); mpv_set_option_string(h, "ao", "null"); mpv_set_option_string(h, "idle", "yes");
    mpv_set_option_string(h, "config", "no"); mpv_set_option_string(h, "terminal", "no");
    const int rc = mpv_initialize(h);
    if (rc < 0) { c.state = 2; c.detail = QObject::tr("failed to start: %1").arg(QString::fromUtf8(mpv_error_string(rc))); mpv_terminate_destroy(h); return c; }
    auto prop = [h](const char* n) { char* s = mpv_get_property_string(h, n); const QString v = s ? QString::fromUtf8(s) : QString(); if (s) mpv_free(s); return v; };
    c.detail = QObject::tr("libmpv %1 starts fine").arg(prop("mpv-version").remove(QStringLiteral("mpv ")).section(' ', 0, 0));
    mpv_terminate_destroy(h);
    return c;
}
}

QVector<Check> runCore(const QString& dataDir, bool network, bool engine, bool basics) {
    QVector<Check> out;
    auto add = [&](const QString& n, const QString& d, int st, bool fixable = false, const QString& fix = {}) { out.push_back({n, d, st, fixable, fix}); };
    if (engine) { Check e = engineCheck(); out.push_back(e); }
    if (basics) {
        QDir().mkpath(dataDir);
        QFile probe(dataDir + "/.doctor");
        const bool writable = probe.open(QIODevice::WriteOnly); probe.close(); probe.remove();
        add(QObject::tr("Data folder"), writable ? QDir::toNativeSeparators(dataDir) : QObject::tr("can't write here (%1)").arg(QDir::toNativeSeparators(dataDir)), writable ? 0 : 2);
        const qint64 freeB = QStorageInfo(dataDir).bytesAvailable();
        add(QObject::tr("Disk space"), sizeText(freeB) + QObject::tr(" free"), freeB > 300ll * 1024 * 1024 ? 0 : 1);
    }
    // secure connections, which the update check needs
    {
        const bool ssl = QSslSocket::supportsSsl();
        add(QObject::tr("Secure connections"), ssl ? QObject::tr("available (%1)").arg(QSslSocket::activeBackend()) : QObject::tr("not available, so updates can't be checked"), ssl ? 0 : 1);
    }
    // the files kinoz keeps: damaged ones are restored from the copy made at the previous start, or set aside
    {
        int bad = 0, restorable = 0;
        QStringList names;
        for (const char* n : {"settings.json", "resume.json", "marks.json", "music.json"}) {
            const QString p = dataDir + "/" + QString::fromLatin1(n);
            bool exists = false;
            if (validJson(p, &exists) || !exists) continue;
            ++bad; names << QString::fromLatin1(n);
            if (validJson(p + ".bak")) ++restorable;
        }
        if (!bad) add(QObject::tr("Settings files"), QObject::tr("healthy"), 0);
        else add(QObject::tr("Settings files"), QObject::tr("%1 damaged (%2); %3 can be restored from a backup").arg(bad).arg(names.join(", ")).arg(restorable), 1, true, "restoreSettings");
    }
    // crash reports and the crash streak
    {
        QStringList reports;
        for (const QFileInfo& fi : QDir(dataDir + "/logs").entryInfoList({"crash.*", "*.abort.txt", "*.terminate.txt"}, QDir::Files)) if (fi.size() > 0) reports << fi.fileName();
        double streak = 0;
        QFile sf(dataDir + "/settings.json");
        if (sf.open(QIODevice::ReadOnly)) streak = QJsonDocument::fromJson(sf.readAll()).object().value("crashStreak").toDouble();
        if (reports.isEmpty() && streak < 1) add(QObject::tr("Crashes"), QObject::tr("none recorded"), 0);
        else add(QObject::tr("Crashes"), QObject::tr("%1 crash report(s) in the logs folder, %2 abnormal exit(s) in a row").arg(reports.size()).arg(int(streak)), streak >= 2 ? 2 : 1, true, "clearCrash");
    }
    // the updater: what happened last, and files an interrupted update may have left
    {
        QFile sf(dataDir + "/settings.json");
        QJsonObject s; if (sf.open(QIODevice::ReadOnly)) s = QJsonDocument::fromJson(sf.readAll()).object();
        const QString last = s.value("updateLast").toString();
        const qint64 at = qint64(s.value("updateLastAt").toDouble());
        const QString when = at > 0 ? QDateTime::fromSecsSinceEpoch(at).toString(QStringLiteral("yyyy-MM-dd HH:mm")) : QObject::tr("never");
        const bool failed = last.contains(QLatin1String("failed"));
        add(QObject::tr("Updates"), QObject::tr("version %1, last check %2%3").arg(QStringLiteral(APP_VERSION), when, last.isEmpty() ? QString() : QStringLiteral(": ") + last), failed ? 1 : 0);
        const QString stage = dataDir + "/tmp/update";
        const qint64 leftover = dirSize(stage);
        const bool pending = QFile::exists(stage + "/pending.json");
        const bool failedVer = s.contains("updateFailedVersion");
        if (leftover == 0 && !failedVer) add(QObject::tr("Update files"), QObject::tr("nothing left over"), 0);
        else add(QObject::tr("Update files"), pending ? QObject::tr("an update (%1) is downloaded and waits for the next start").arg(sizeText(leftover))
                                                      : failedVer ? QObject::tr("an update could not be installed; %1 left over").arg(sizeText(leftover)) : QObject::tr("%1 of unfinished download left over").arg(sizeText(leftover)),
                 pending ? 0 : 1, !pending, "clearUpdate");
    }
    // caches and temporary files
    {
        const qint64 thumbs = dirSize(dataDir + "/cache/thumbs"), logs = dirSize(dataDir + "/logs"), tmp = dirSize(dataDir + "/tmp") - dirSize(dataDir + "/tmp/update");
        add(QObject::tr("Thumbnail cache"), sizeText(thumbs), thumbs > 800ll * 1024 * 1024 ? 1 : 0, thumbs > 800ll * 1024 * 1024, "clearThumbs");
        add(QObject::tr("Logs"), sizeText(logs), logs > 50ll * 1024 * 1024 ? 1 : 0, logs > 50ll * 1024 * 1024, "clearLogs");
        if (tmp > 100ll * 1024 * 1024) add(QObject::tr("Temporary files"), sizeText(tmp), 1, true, "clearTemp");
    }
    logicChecks(dataDir, out);
    if (network) {                                                           // only a connection test: nothing is sent
        QTcpSocket s;
        s.connectToHost(QStringLiteral("github.com"), 443);
        const bool ok = s.waitForConnected(4000);
        add(QObject::tr("Update server"), ok ? QObject::tr("github.com is reachable") : QObject::tr("github.com can't be reached; updates need it"), ok ? 0 : 1);
        s.abort();
    }
    return out;
}

QVector<Check> runLogicCheck(const QString& exeIn, int timeoutMs) {
    QVector<Check> out;
    const QString exe = exeIn.isEmpty() ? QCoreApplication::applicationFilePath() : exeIn;
    QTemporaryDir tmp;
    if (!tmp.isValid()) { out.push_back({QObject::tr("Logic check"), QObject::tr("couldn't create a temporary folder"), 2, false, {}}); return out; }
    const QString data = tmp.path() + "/data", media = tmp.path() + "/media";
    QDir().mkpath(data); QDir().mkpath(media);
    QStringList files;
    for (const char* n : {"logic-a.wav", "logic-b.wav"}) {                         // 20 s of a quiet tone each: 8 kHz, mono, 16 bit
        QByteArray pcm(8000 * 2 * 20, '\0'), h;
        for (int i = 0; i < 8000 * 20; ++i) { const qint16 v = qint16(2000.0 * ((i / 18) % 2 ? 1 : -1)); pcm[2 * i] = char(v & 0xff); pcm[2 * i + 1] = char((v >> 8) & 0xff); }
        auto le32 = [&h](quint32 v) { for (int i = 0; i < 4; ++i) h.append(char((v >> (8 * i)) & 0xff)); };
        auto le16 = [&h](quint16 v) { h.append(char(v & 0xff)); h.append(char(v >> 8)); };
        h.append("RIFF"); le32(36 + pcm.size()); h.append("WAVEfmt "); le32(16); le16(1); le16(1); le32(8000); le32(16000); le16(2); le16(16); h.append("data"); le32(pcm.size());
        QFile w(media + "/" + QString::fromLatin1(n));
        if (!w.open(QIODevice::WriteOnly)) { out.push_back({QObject::tr("Logic check"), QObject::tr("couldn't write a test file"), 2, false, {}}); return out; }
        w.write(h); w.write(pcm);
        files << w.fileName();
    }
    QProcess p;
    QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
    env.insert("KINOZ_SILENT", "1"); env.insert("KINOZ_OFFSCREEN", "1"); env.insert("KINOZ_DATA_DIR", data);
    p.setProcessEnvironment(env);
    p.setProgram(exe);
    p.setArguments(QStringList{QStringLiteral("--selftest"), QStringLiteral("--lite")} + files);
    QElapsedTimer t; t.start();
    p.start();
    if (!p.waitForStarted(8000)) { out.push_back({QObject::tr("Logic check"), QObject::tr("couldn't start the test copy of kinoz"), 2, false, {}}); return out; }
    if (!p.waitForFinished(timeoutMs)) { p.kill(); p.waitForFinished(3000); out.push_back({QObject::tr("Logic check"), QObject::tr("did not finish in time"), 2, false, {}}); return out; }
    QFile rep(data + "/logs/selftest.txt");
    if (!rep.open(QIODevice::ReadOnly)) { out.push_back({QObject::tr("Logic check"), QObject::tr("the test produced no report (exit code %1)").arg(p.exitCode()), 2, false, {}}); return out; }
    int pass = 0, fail = 0; bool done = false;
    for (const QString& line : QString::fromUtf8(rep.readAll()).split('\n')) {
        if (line.startsWith(QLatin1String("PASS  "))) ++pass;
        else if (line.startsWith(QLatin1String("FAIL  "))) { ++fail; out.push_back({QObject::tr("Failed step"), line.mid(6).section(QStringLiteral("   ["), 0, 0), 2, false, {}}); }
        else if (line.startsWith(QLatin1String("DONE"))) done = true;
    }
    const QString summary = QObject::tr("%1 of %2 steps passed in %3 s").arg(pass).arg(pass + fail).arg(t.elapsed() / 1000);
    out.push_front({QObject::tr("Logic check"), done ? summary : summary + QObject::tr(" (the test ended early)"), fail || !done ? 2 : 0, false, {}});
    return out;
}

void applyCoreFix(const QString& id, const QString& dataDir) {
    Log::info("doctor", QStringLiteral("fix: %1").arg(id));
    auto wipeFiles = [](const QString& dir, const QStringList& filters, const QString& keep = {}) {
        for (const QFileInfo& fi : QDir(dir).entryInfoList(filters, QDir::Files)) if (fi.fileName() != keep) QFile::remove(fi.absoluteFilePath());
    };
    auto editSettings = [&](const std::function<void(QJsonObject&)>& fn) {
        const QString p = dataDir + "/settings.json";
        QFile f(p);
        QJsonObject o;
        if (f.open(QIODevice::ReadOnly)) { o = QJsonDocument::fromJson(f.readAll()).object(); f.close(); }
        fn(o);
        QSaveFile out(p);
        if (out.open(QIODevice::WriteOnly)) { out.write(QJsonDocument(o).toJson(QJsonDocument::Compact)); out.commit(); }
    };
    auto editJsonFile = [&](const QString& name, const std::function<void(QJsonObject&)>& fn) {
        const QString p = dataDir + "/" + name;
        QFile f(p); QJsonObject o;
        if (!f.open(QIODevice::ReadOnly)) return;
        o = QJsonDocument::fromJson(f.readAll()).object(); f.close();
        fn(o);
        QSaveFile out(p);
        if (out.open(QIODevice::WriteOnly)) { out.write(QJsonDocument(o).toJson(QJsonDocument::Compact)); out.commit(); }
    };
    if (id == "dropMute") editSettings([](QJsonObject& o) { o.remove("muted"); });
    else if (id == "setVolume") editSettings([](QJsonObject& o) { o.insert("volume", 70); });
    else if (id == "restoreNormal") editSettings([](QJsonObject& o) {
        const QJsonObject prev = o.value("safePrev").toObject();
        o.insert("decode", prev.value("decode").toInt(0)); o.insert("glass", prev.value("glass").toBool(true)); o.insert("fsSafe", prev.value("fsSafe").toBool(false));
        o.remove("safePrev"); o.remove("safeActive"); o.remove("safeClean"); o.remove("crashStreak");
    });
    else if (id == "clearClock") editSettings([](QJsonObject& o) { o.remove("lastUpdateCheck"); });
    else if (id == "clearSkipped") editSettings([](QJsonObject& o) { o.remove("skippedVersion"); });
    else if (id == "dropMissingFolders") editSettings([](QJsonObject& o) {
        QJsonArray keep;
        for (const auto& v : o.value("recentFolders").toArray()) { const QString p = v.toObject().value("p").toString(); if (!looksLocalPath(p) || !pathGone(p, true)) keep.append(v); }
        o.insert("recentFolders", keep);
        for (const char* k : {"lastFolder", "pickerLast"}) { const QString p = o.value(QLatin1String(k)).toString(); if (looksLocalPath(p) && pathGone(p, true)) o.remove(QLatin1String(k)); }
    });
#ifdef Q_OS_WIN
    else if (id == "dropMissingResume") editJsonFile(QStringLiteral("resume.json"), [](QJsonObject& o) {
        const QStringList keys = o.keys();
        for (const QString& k : keys) if (looksLocalPath(k) && pathGone(k, false)) o.remove(k);
    });
#endif
    else if (id == "restoreSettings") {
        for (const char* n : {"settings.json", "resume.json", "marks.json", "music.json"}) {
            const QString p = dataDir + "/" + QString::fromLatin1(n);
            bool exists = false;
            if (validJson(p, &exists) || !exists) continue;
            QFile::remove(p + ".corrupt"); QFile::copy(p, p + ".corrupt");
            QFile::remove(p);
            if (validJson(p + ".bak")) QFile::copy(p + ".bak", p);
        }
    } else if (id == "clearCrash") {
        wipeFiles(dataDir + "/logs", {"crash.*", "*.abort.txt", "*.terminate.txt"});
        editSettings([](QJsonObject& o) { o.remove("crashStreak"); });
    } else if (id == "clearUpdate") {
        wipeFiles(dataDir + "/tmp/update", {"*"});
        editSettings([](QJsonObject& o) { o.remove("updateFailedVersion"); o.insert("updateAttempts", 0); });
    } else if (id == "clearThumbs") wipeFiles(dataDir + "/cache/thumbs", {"*.jpg"});
    else if (id == "clearLogs") wipeFiles(dataDir + "/logs", {"*"}, QStringLiteral("app.log"));
    else if (id == "clearTemp") {
        for (const QFileInfo& fi : QDir(dataDir + "/tmp").entryInfoList(QDir::Files | QDir::Dirs | QDir::NoDotAndDotDot))
            if (fi.fileName() != QLatin1String("update")) { if (fi.isDir()) QDir(fi.absoluteFilePath()).removeRecursively(); else QFile::remove(fi.absoluteFilePath()); }
    }
}

QString textReport(const QVector<Check>& checks) {
    QString r;
    int warn = 0, bad = 0;
    for (const Check& c : checks) {
        const char* mark = c.state == 0 ? "OK   " : c.state == 1 ? "WARN " : "FAIL ";
        r += QStringLiteral("%1%2: %3%4\n").arg(QLatin1String(mark), c.name, c.detail, c.fixable && c.state > 0 ? QStringLiteral("  [fixable]") : QString());
        warn += c.state == 1; bad += c.state == 2;
    }
    r += QStringLiteral("\n%1 checks, %2 warning(s), %3 problem(s)\n").arg(checks.size()).arg(warn).arg(bad);
    return r;
}

int runTextMode(const QStringList& args) {
#ifdef Q_OS_WIN
    if (AttachConsole(ATTACH_PARENT_PROCESS)) { FILE* f = nullptr; freopen_s(&f, "CONOUT$", "w", stdout); }
#endif
    const QString data = Paths::dataDir();
    QVector<Check> checks = runCore(data, true, true, true);
    if (args.contains(QStringLiteral("--logic"))) checks += runLogicCheck();
    QTextStream out(stdout);
    out << "kinoz " << APP_VERSION << " health check (" << QDir::toNativeSeparators(data) << ")\n\n" << textReport(checks);
    if (args.contains(QStringLiteral("--fix"))) {
        int fixed = 0;
        QSet<QString> done;
        for (const Check& c : checks) if (c.state > 0 && c.fixable && !done.contains(c.fix)) { applyCoreFix(c.fix, data); done.insert(c.fix); ++fixed; out << "fixed: " << c.name << "\n"; }
        if (!fixed) out << "nothing to fix\n";
    } else {
        for (const Check& c : checks) if (c.state > 0 && c.fixable) { out << "Run `kinoz --doctor --fix` (or --doctor-text --fix) to repair the fixable items.\n"; break; }
    }
    out.flush();
    QFile rep(data + "/logs/doctor.txt");
    if (rep.open(QIODevice::WriteOnly | QIODevice::Truncate | QIODevice::Text)) rep.write(textReport(checks).toUtf8());
    int bad = 0; for (const Check& c : checks) bad += c.state == 2;
    return bad ? 1 : 0;
}
}
