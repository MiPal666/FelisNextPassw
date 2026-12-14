#!/usr/bin/env python3
"""Generate a separate, non-installable, synthetic Secrets lock QA executable.
The normal application source, package, settings and credential IDs are untouched.
"""
import argparse
from pathlib import Path
import shutil

ROOT = Path(__file__).resolve().parents[1]
REPLACEMENTS = [
    [
        "#include <QGuiApplication>",
        "#include <QGuiApplication>\n#include <QTemporaryDir>\n#include <QUuid>"
    ],
    [
        "static QString viewSettingsPath() {\n    return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation)\n            + QStringLiteral(\"/cz.feliscatus/FelisNextPassw/view.ini\");\n}",
        "static QString qaSuffix() {\n    static const QString suffix = QUuid::createUuid().toString();\n    return suffix;\n}\nstatic QString viewSettingsPath() {\n    static QTemporaryDir directory;\n    if (!directory.isValid()) qFatal(\"Cannot create isolated QA settings directory\");\n    return directory.path() + QStringLiteral(\"/view.ini\");\n}"
    ],
    [
        "return Secret::Identifier(legacy ? QStringLiteral(\"FelisNextPassw/session\") : QStringLiteral(\"FelisNextPassw/session-pin-v2\"), QString(), QStringLiteral(\"org.sailfishos.secrets.plugin.storage.sqlite\"));",
        "return Secret::Identifier(QStringLiteral(\"FelisNextPassw-QA/\") + qaSuffix() + (legacy ? QStringLiteral(\"/legacy\") : QStringLiteral(\"/pin\")), QString(), QStringLiteral(\"org.sailfishos.secrets.plugin.storage.sqlite\"));"
    ],
    [
        "    Q_INVOKABLE void unlockPin(",
        "    // Generated test-only code: no real account, storage ID or settings.\n    bool qaLockIssued = false, qaImmediateLockOk = false, qaCompletionScheduled = false;\n    void qaStart() {\n        qInfo() << \"QA synthetic Secrets ID suffix:\" << qaSuffix();\n        m_base = QUrl(\"https://127.0.0.1:9\");\n        m_user = QStringLiteral(\"synthetic-fixture\");\n        m_token = QStringLiteral(\"not-a-real-app-password\");\n        const QByteArray json = QJsonDocument(QJsonObject{{\"server\", m_base.toString()},\n            {\"user\", m_user}, {\"token\", m_token}}).toJson(QJsonDocument::Compact);\n        FnpPin::Bytes plain(json.begin(), json.end()), encrypted;\n        FnpPin::Pepper pepper{};\n        const bool ok = FnpPin::newPepper(pepper) && FnpPin::seal(\"123456\", pepper, plain, encrypted);\n        FnpPin::wipe(plain);\n        if (!ok) { qCritical(\"FAIL: synthetic encryption\"); QCoreApplication::exit(1); return; }\n        const QJsonObject wrapper{{\"format\", QStringLiteral(\"fnp-pin-v1\")},\n            {\"pepper\", QString::fromLatin1(QByteArray(reinterpret_cast<const char*>(pepper.data()), int(pepper.size())).toBase64())},\n            {\"envelope\", QString::fromLatin1(QByteArray(reinterpret_cast<const char*>(encrypted.data()), int(encrypted.size())).toBase64())}};\n        FnpPin::wipe(pepper); FnpPin::wipe(encrypted);\n        connect(this, &Controller::changed, this, [this]() {\n            if (!qaLockIssued || qaCompletionScheduled) return;\n            if (m_state != \"locked\" && m_state != \"connected\" && m_state != \"readError\" && m_state != \"storeError\") return;\n            qaCompletionScheduled = true;\n            QTimer::singleShot(0, this, [this]() { qaFinish(); });\n        });\n        writeSecret(QJsonDocument(wrapper).toJson(QJsonDocument::Compact));\n    }\n    void qaFinish() {\n        const bool passed = qaImmediateLockOk && m_state == \"locked\" && m_stored &&\n            m_token.isEmpty() && m_user.isEmpty() && m_base.isEmpty() &&\n            !m_envelope.empty() && m_apiSession.isEmpty() && !m_apiReply &&\n            !m_vaultReady && m_records.isEmpty() && m_pendingRecords.isEmpty();\n        qInfo() << \"QA completion state:\" << m_state << \"stored:\" << m_stored;\n        removeSecret(false, [passed](bool removed, int code) {\n            if (!removed) qCritical() << \"FAIL: synthetic record cleanup\" << code;\n            if (passed && removed) qInfo(\"PASS: locked during an active Secrets store; verified storage; no restored session; synthetic record removed\");\n            else qCritical(\"FAIL: Secrets lock transition\");\n            QCoreApplication::exit(passed && removed ? 0 : 1);\n        });\n    }\n    Q_INVOKABLE void unlockPin("
    ],
    [
        "        }); r->startRequest();\n    }\n    void deleteSecret() {",
        "        }); r->startRequest();\n        if (r->status() != Request::Active) {\n            qWarning(\"INCONCLUSIVE: StoreSecretRequest did not remain active\");\n            QCoreApplication::exit(2);\n            return;\n        }\n        qaLockIssued = true;\n        lockNow();\n        qaImmediateLockOk = m_token.isEmpty() && m_state == \"working\";\n        qInfo() << \"QA lock invoked while StoreSecretRequest was active:\" << qaImmediateLockOk;\n    }\n    void deleteSecret() {"
    ]
]
QA_MAIN = "int main(int argc, char **argv) {\n    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));\n    Controller controller;\n    QTimer::singleShot(0, &controller, [&controller]() { controller.qaStart(); });\n    QTimer::singleShot(60000, app.data(), []() {\n        qCritical(\"INCONCLUSIVE: QA timeout; only the printed random QA identifier may remain\");\n        QCoreApplication::exit(2);\n    });\n    return app->exec();\n}\n#include \"main.moc\"\n"
QA_PROJECT = "QT += core gui qml quick dbus network\nCONFIG += c++11 link_pkgconfig\nCONFIG -= app_bundle\nPKGCONFIG += sailfishapp sailfishsecrets\nINCLUDEPATH += /usr/include/Sailfish\nTARGET = harbour-felisnextpassw-qa\nSOURCES += main.cpp security/pincrypto.cpp\nHEADERS += security/pincrypto.h security/boundedreply.h security/networkpolicy.h passwordgenerator.h writeverification.h tagrelations.h recordurl.h customfields.h\nisEmpty(SODIUM_DIR): error(Set SODIUM_DIR to the target-architecture built libsodium src/libsodium directory)\n!exists($$SODIUM_DIR/.libs/libsodium.a): error(Bundled target libsodium archive missing)\nINCLUDEPATH += $$SODIUM_DIR/include\nLIBS += $$SODIUM_DIR/.libs/libsodium.a -pthread\n"

def generate(out):
    source = (ROOT / "main.cpp").read_text()
    for before, after in REPLACEMENTS:
        if source.count(before) != 1:
            raise SystemExit("Unexpected source anchor; refusing to generate fixture: " + before[:90])
        source = source.replace(before, after)
    marker = "int main(int argc, char **argv) {"
    if source.count(marker) != 1:
        raise SystemExit("Unexpected main()")
    source = source.split(marker, 1)[0] + QA_MAIN
    if "FelisNextPassw/session" in source or "/cz.feliscatus/FelisNextPassw/view.ini" in source:
        raise SystemExit("Production storage reference remains; refusing to generate fixture")
    out.mkdir(parents=True, exist_ok=False)
    (out / "main.cpp").write_text(source)
    (out / "secrets-lock-fixture.pro").write_text(QA_PROJECT)
    for name in ("passwordgenerator.h", "writeverification.h", "tagrelations.h", "recordurl.h", "customfields.h"):
        shutil.copy2(ROOT / name, out / name)
    shutil.copytree(ROOT / "security", out / "security")
    print("Generated isolated QA source at", out)

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("out", type=Path)
    generate(parser.parse_args().out.resolve())
