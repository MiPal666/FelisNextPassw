#!/usr/bin/env python3
"""Generate isolated PIN persistence fault QA; never use production IDs/settings."""
import argparse
from pathlib import Path
import shutil
from prepare_secrets_lock_fixture import ROOT, REPLACEMENTS, QA_PROJECT

PATH_CODE = r'''static int qaCase = 0, qaFailAt = 0, qaWrites = 0, qaDecrypts = 0;
static bool qaBlocked = false;
static QString viewSettingsPath() {
    static QTemporaryDir directory;
    if (!directory.isValid()) qFatal("Cannot create isolated QA settings directory");
    const QString prefix = directory.path() + QStringLiteral("/case-%1").arg(qaCase);
    if (!QDir().mkpath(prefix)) qFatal("Cannot create QA case directory");
    if (qaBlocked) {
        const QString obstacle = prefix + "/not-a-directory";
        QFile file(obstacle);
        if (!file.exists()) {
            if (!file.open(QIODevice::WriteOnly) || file.write("x", 1) != 1)
                qFatal("Cannot create QA path obstacle");
        }
        return obstacle + "/view.ini";
    }
    return prefix + "/view.ini";
}'''
TEST_CODE = r'''    // QA only: synthetic credential envelope, no Secrets request.
    bool qaRun(int failAt, bool wrong) {
        qaFailAt = failAt; qaWrites = 0; qaDecrypts = 0; qaBlocked = false;
        m_failedPins = 0; m_retryUntil = 0; m_pinWaiting = false;
        m_screenOff = false; m_tkLocked = false;
        m_stored = true;
        const QByteArray json = QJsonDocument(QJsonObject{
            {"server", "https://127.0.0.1:9"}, {"user", "synthetic-fixture"},
            {"token", "not-a-real-app-password"}}).toJson(QJsonDocument::Compact);
        FnpPin::Bytes plain(json.begin(), json.end());
        const bool sealed = FnpPin::newPepper(m_pepper) &&
            FnpPin::seal("123456", m_pepper, plain, m_envelope);
        FnpPin::wipe(plain);
        if (!sealed) { qCritical("FAIL: fixture encryption"); return false; }
        m_state = "locked";
        unlockPin(wrong ? QStringLiteral("654321") : QStringLiteral("123456"));
        qaBlocked = false;
        QSettings saved(viewSettingsPath(), QSettings::IniFormat);
        saved.sync();
        const int expectedDecrypts = failAt == 1 ? 0 : 1;
        const bool passed = qaWrites == failAt && qaDecrypts == expectedDecrypts &&
            m_state == "readError" && m_token.isEmpty() && m_user.isEmpty() &&
            m_base.isEmpty() && m_envelope.empty() &&
            std::all_of(m_pepper.begin(), m_pepper.end(), [](unsigned char b) { return b == 0; }) &&
            !m_vaultReady && !m_apiReply && m_apiSession.isEmpty() &&
            saved.status() == QSettings::NoError &&
            saved.value("security/failedPins", 0).toInt() == (failAt == 1 ? 0 : 1) &&
            (failAt == 1 || saved.value("security/retryUntil", 0).toLongLong() > 0);
        qInfo() << (passed ? "PASS" : "FAIL") << "case" << qaCase << "state" << m_state
                << "writes" << qaWrites << "decryptions" << qaDecrypts;
        return passed;
    }
'''
QA_MAIN = r'''int main(int argc, char **argv) {
    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    bool ok = true;
    for (qaCase = 1; qaCase <= 3; ++qaCase) {
        Controller controller;
        const bool passed = controller.qaRun(qaCase == 1 ? 1 : 2, qaCase == 2);
        ok = passed && ok;
    }
    if (ok) qInfo("PASS: PIN persistence fault injection (3/3)");
    return ok ? 0 : 1;
}
#include "main.moc"
'''

def generate(out):
    source = (ROOT / "main.cpp").read_text()
    def replace(before, after):
        nonlocal source
        if source.count(before) != 1:
            raise SystemExit("Unexpected source anchor: " + before[:90])
        source = source.replace(before, after)
    replace(REPLACEMENTS[0][0], REPLACEMENTS[0][1] + "\n#include <QDir>")
    replace(REPLACEMENTS[1][0], PATH_CODE + '\nstatic QString qaSuffix() { return QUuid::createUuid().toString(); }')
    replace(REPLACEMENTS[2][0], REPLACEMENTS[2][1])
    replace("    Q_INVOKABLE void unlockPin(", TEST_CODE + "    Q_INVOKABLE void unlockPin(")
    replace('if (m_state != "locked" || m_pinWaiting || qGuiApp->applicationState() != Qt::ApplicationActive || m_screenOff || m_tkLocked) return;',
            'if (m_state != "locked" || m_pinWaiting || m_screenOff || m_tkLocked) return; // QA synthetic foreground only')
    replace("    bool persistPinWait() {", "    bool persistPinWait() {\n        qaBlocked = (++qaWrites == qaFailAt);")
    replace("        const bool ok = FnpPin::open(digits, m_pepper, m_envelope, plain);",
            "        ++qaDecrypts;\n        const bool ok = FnpPin::open(digits, m_pepper, m_envelope, plain);")
    replace("    void connected(const QString &message) {",
            '    void connected(const QString &message) {\n        qFatal("FAIL: fault injection unexpectedly entered connected");')
    marker = "int main(int argc, char **argv) {"
    if source.count(marker) != 1:
        raise SystemExit("Unexpected main()")
    source = source.split(marker, 1)[0] + QA_MAIN
    if "FelisNextPassw/session" in source or "/cz.feliscatus/FelisNextPassw/view.ini" in source:
        raise SystemExit("Production storage reference remains")
    out.mkdir(parents=True, exist_ok=False)
    (out / "main.cpp").write_text(source)
    (out / "pin-fault-fixture.pro").write_text(QA_PROJECT.replace("harbour-felisnextpassw-qa", "harbour-felisnextpassw-pin-qa"))
    for name in ("passwordgenerator.h", "writeverification.h", "tagrelations.h", "recordurl.h", "customfields.h"):
        shutil.copy2(ROOT / name, out / name)
    shutil.copytree(ROOT / "security", out / "security")
    print("Generated isolated PIN QA source at", out)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    generate(parser.parse_args().out.resolve())
