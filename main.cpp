#include <QGuiApplication>
#include <QTranslator>
#include <QLocale>
#include <QFile>
#include <QQuickView>
#include <QQmlContext>
#include <QScopedPointer>
#include <QDesktopServices>
#include <QNetworkAccessManager>
#include <QNetworkReply>
#include <QNetworkRequest>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonArray>
#include <QVariantList>
#include <QVector>
#include <QClipboard>
#include <QSettings>
#include <sys/stat.h>
#include <QStandardPaths>
#include <QDebug>
#include <QStringList>
#include <algorithm>
#include <QTimer>
#include <QElapsedTimer>
#include <QDateTime>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QPointer>
#include <QUrlQuery>
#include <QBuffer>
#include <QRegularExpression>
#include <QCryptographicHash>
#include <functional>
#include <sodium.h>
#include "security/pincrypto.h"
#include "security/boundedreply.h"
#include "passwordgenerator.h"
#include "writeverification.h"
#include "tagrelations.h"
#include "recordurl.h"
#include "customfields.h"
#include <sailfishapp.h>
#include <Secrets/secretmanager.h>
#include <Secrets/secret.h>
#include <Secrets/storesecretrequest.h>
#include <Secrets/storedsecretrequest.h>
#include <Secrets/deletesecretrequest.h>
using namespace Sailfish::Secrets;

static QString viewSettingsPath() {
    return QStandardPaths::writableLocation(QStandardPaths::ConfigLocation)
            + QStringLiteral("/cz.feliscatus/FelisNextPassw/view.ini");
}

static bool restrictViewSettings(const QString &path) {
    if (!QFile::setPermissions(path, QFile::ReadOwner | QFile::WriteOwner)) {
        qWarning() << "Unable to restrict view settings permissions";
        return false;
    }
    return true;
}

static bool syncViewSettings(QSettings &settings) {
    settings.sync();
    if (settings.status() != QSettings::NoError) return false;
    return restrictViewSettings(settings.fileName());
}

// Only UI translation: protocol/state strings, record data, and security decisions stay unchanged.
class UiTranslator final : public QTranslator {
public:
    UiTranslator() {
        if (QLocale().language() != QLocale::Czech) return;
        QFile file(QStringLiteral(":/translations/cs.json"));
        if (file.open(QIODevice::ReadOnly)) dictionary = QJsonDocument::fromJson(file.readAll()).object();
        keys = dictionary.keys();
        std::sort(keys.begin(), keys.end(), [](const QString &a, const QString &b) { return a.size() > b.size(); });
    }
    bool isEmpty() const override { return dictionary.isEmpty(); }
    QString translate(const char *context, const char *source, const char * = nullptr, int = -1) const override {
        const QByteArray ctx(context);
        if (ctx != "main" && ctx != "ActionHeader" && ctx != "FolderPicker" && ctx != "Scope") return QString();
        const auto key = QString::fromUtf8(source);
        return dictionary.value(key).toString();
    }
    QString message(const QString &source) const {
        if (dictionary.isEmpty() || source.isEmpty()) return source;
        if (dictionary.contains(source)) return dictionary.value(source).toString();
        // Match only the application's fixed diagnostics and numeric placeholders.
        // No vault data is passed to this function.
        QString result;
        int offset = 0;
        while (offset < source.size()) {
            bool matched = false;
            for (const auto &key : keys) {
                if (key.contains(QStringLiteral("%1"))) {
                    QString pattern;
                    int start = 0;
                    for (int i = 0; i + 1 < key.size(); ++i) {
                        if (key.at(i) != QLatin1Char('%') || (key.at(i+1) != QLatin1Char('1') && key.at(i+1) != QLatin1Char('2'))) continue;
                        pattern += QRegularExpression::escape(key.mid(start, i-start)) + QStringLiteral("(-?[0-9]+)");
                        start = i + 2; ++i;
                    }
                    pattern += QRegularExpression::escape(key.mid(start));
                    const auto match = QRegularExpression(pattern).match(source, offset, QRegularExpression::NormalMatch, QRegularExpression::AnchoredMatchOption);
                    if (!match.hasMatch()) continue;
                    QString value = dictionary.value(key).toString();
                    for (int n=1; n<=match.lastCapturedIndex(); ++n) value.replace(QStringLiteral("%") + QString::number(n), match.captured(n));
                    result += value; offset += match.capturedLength(); matched = true; break;
                }
                if ((key.size() > 15 || key == "network error" || key == "; check ") && source.midRef(offset, key.size()) == key) {
                    result += dictionary.value(key).toString(); offset += key.size(); matched = true; break;
                }
            }
            if (!matched) result += source.at(offset++);
        }
        return result;
    }
private:
    QJsonObject dictionary;
    QStringList keys;
};
static UiTranslator *uiTranslator = nullptr;

class Controller : public QObject {
    Q_OBJECT
    Q_PROPERTY(QString state READ state NOTIFY changed)
    Q_PROPERTY(QString message READ message NOTIFY changed)
    Q_PROPERTY(QString account READ account NOTIFY changed)
    Q_PROPERTY(QString server READ server NOTIFY changed)
    Q_PROPERTY(bool vaultBusy READ vaultBusy NOTIFY vaultChanged)
    Q_PROPERTY(QString vaultMessage READ vaultMessage NOTIFY vaultChanged)
    Q_PROPERTY(QVariantList records READ records NOTIFY vaultChanged)
    Q_PROPERTY(QVariantList folders READ folders NOTIFY vaultChanged)
    Q_PROPERTY(QVariantList trashFolders READ trashFolders NOTIFY vaultChanged)
    Q_PROPERTY(QVariantList tags READ tags NOTIFY vaultChanged)
    Q_PROPERTY(QVariantList trashTags READ trashTags NOTIFY vaultChanged)
    Q_PROPERTY(int recordCount READ recordCount NOTIFY vaultChanged)
    Q_PROPERTY(bool descending READ descending WRITE setDescending NOTIFY sortChanged)
    Q_PROPERTY(bool canWrite READ canWrite NOTIFY vaultChanged)
    Q_PROPERTY(QString writeWarning READ writeWarning NOTIFY vaultChanged)
    Q_PROPERTY(bool pinWaiting READ pinWaiting NOTIFY changed)
    Q_PROPERTY(int lockSeconds READ lockSeconds WRITE setLockSeconds NOTIFY changed)
    Q_PROPERTY(bool soundEnabled READ soundEnabled WRITE setSoundEnabled NOTIFY soundEnabledChanged)
public:
    explicit Controller(QObject *parent = nullptr) : QObject(parent) {
        ::umask(0077);
        if (QFile::exists(viewSettingsPath()))
            restrictViewSettings(viewSettingsPath());
        QSettings settings(viewSettingsPath(), QSettings::IniFormat);
        settings.setFallbacksEnabled(false);
        m_descending = settings.value("view/descending", false).toBool();
        m_soundEnabled = settings.value("view/soundEnabled", false).toBool();
        m_lockSeconds = settings.value("security/lockSeconds", 30).toInt();
        if (m_lockSeconds != 0 && m_lockSeconds != 30 && m_lockSeconds != 60 && m_lockSeconds != 300) m_lockSeconds = 30;
        m_failedPins = qBound(0, settings.value("security/failedPins", 0).toInt(), 6);
        m_retryUntil = settings.value("security/retryUntil", 0).toLongLong();
        m_pinTimer.setSingleShot(true);
        connect(&m_pinTimer, &QTimer::timeout, this, &Controller::updatePinWait);
        m_backgroundTimer.setSingleShot(true);
        connect(&m_backgroundTimer, &QTimer::timeout, this, [this]() {
            if (!monitorReady() || m_screenOff || m_tkLocked) lockNow();
            else lockVault();
        });
        connect(qGuiApp, &QCoreApplication::aboutToQuit, this, &Controller::clearCopied);
        connect(qGuiApp, &QGuiApplication::applicationStateChanged, this, &Controller::applicationStateChanged);
        auto bus = QDBusConnection::systemBus();
        m_displaySubscribed = bus.connect("com.nokia.mce", "/com/nokia/mce/signal", "com.nokia.mce.signal", "display_status_ind", this, SLOT(displayChanged(QString)));
        m_tkSubscribed = bus.connect("com.nokia.mce", "/com/nokia/mce/signal", "com.nokia.mce.signal", "tklock_mode_ind", this, SLOT(tkChanged(QString)));
        queryMce("get_display_status", true);
        queryMce("get_tklock_mode", false);
        if (settings.status() != QSettings::NoError)
            qWarning() << "Unable to read view preferences:" << settings.status();
    }
    ~Controller() override { clearCopied(); wipePinMaterial(); forgetToken(); forgetPollToken(); }
    Q_INVOKABLE QString displayMessage(const QString &source) const { return uiTranslator ? uiTranslator->message(source) : source; }
    Q_INVOKABLE QString scopeCaption(const QString &source) const { return QCoreApplication::translate("Scope", source.toUtf8().constData()); }
    bool pinWaiting() const { return m_pinWaiting; }
    bool soundEnabled() const { return m_soundEnabled; }
    void setSoundEnabled(bool value) {
        if (m_soundEnabled == value) return;
        QSettings settings(viewSettingsPath(), QSettings::IniFormat);
        settings.setFallbacksEnabled(false);
        settings.setValue("view/soundEnabled", value);
        if (!syncViewSettings(settings)) { qWarning() << "Sound preference write failed"; return; }
        m_soundEnabled = value;
        emit soundEnabledChanged();
    }
    int lockSeconds() const { return m_lockSeconds; }
    void setLockSeconds(int value) {
        if (value != 0 && value != 30 && value != 60 && value != 300) return;
        QSettings settings(viewSettingsPath(), QSettings::IniFormat);
        settings.setValue("security/lockSeconds", value);
        if (!syncViewSettings(settings)) { qWarning() << "Lock preference write failed"; return; }
        m_lockSeconds = value; emit changed();
    }
    QString state() const { return m_state; }
    QString message() const { return m_message; }
    QString account() const { return m_user; }
    QString server() const { return m_base.toString(); }
    bool vaultBusy() const { return m_vaultBusy; }
    bool canWrite() const { return m_state == "connected" && !m_user.isEmpty() && !m_user.contains(':') && !m_token.isEmpty() && m_vaultReady && !m_vaultBusy && m_writeWarning.isEmpty(); }
    QString writeWarning() const { return m_writeWarning; }
    Q_INVOKABLE void dismissWriteWarning() { m_writeWarning.clear(); emit vaultChanged(); }
    Q_INVOKABLE QVariantMap generatorPreferences() const {
        QSettings settings(viewSettingsPath(), QSettings::IniFormat);
        settings.setFallbacksEnabled(false);
        int length = settings.value("generator/length", 24).toInt();
        unsigned mask = settings.value("generator/classes", 15).toUInt();
        if (!FnpGenerator::valid(length, mask)) { length = 24; mask = 15; }
        return {{"length", length}, {"classes", mask}, {"excludeAmbiguous", settings.value("generator/excludeAmbiguous", true).toBool()}};
    }
    Q_INVOKABLE bool saveGeneratorPreferences(int length, unsigned mask, bool excludeAmbiguous) {
        if (m_state != "connected" || qGuiApp->applicationState() != Qt::ApplicationActive || !FnpGenerator::valid(length, mask)) return false;
        QSettings settings(viewSettingsPath(), QSettings::IniFormat);
        settings.setFallbacksEnabled(false);
        settings.setValue("generator/length", length);
        settings.setValue("generator/classes", mask);
        settings.setValue("generator/excludeAmbiguous", excludeAmbiguous);
        return syncViewSettings(settings);
    }
    Q_INVOKABLE QString generatePassword(int length, unsigned mask, bool excludeAmbiguous) const {
        if (m_state != "connected" || qGuiApp->applicationState() != Qt::ApplicationActive || !FnpGenerator::valid(length, mask) || sodium_init() < 0) return QString();
        FnpGenerator::Buffer buffer{};
        const bool ok = FnpGenerator::generate(length, mask, excludeAmbiguous, [](uint32_t upper) { return randombytes_uniform(upper); }, buffer);
        const QString result = ok ? QString::fromLatin1(buffer.data(), length) : QString();
        sodium_memzero(buffer.data(), buffer.size());
        return result;
    }
    Q_INVOKABLE bool copyDraftPassword(const QString &value) {
        if (m_state != "connected" || qGuiApp->applicationState() != Qt::ApplicationActive || value.isEmpty()) return false;
        copyValue(value);
        return true;
    }
    Q_INVOKABLE bool canEditRecord(const QString &id) const {
        if (!canWrite()) return false;
        const auto info = recordForId(id);
        if (info.isEmpty()) return false;
        const auto &r = m_records.at(info.value("row").toInt());
        return r.writable && !r.trashed && !r.inheritedTrash && !r.revision.isEmpty();
    }
    Q_INVOKABLE bool canManageRecord(const QString &id, const QString &operation) const {
        if (!canWrite()) return false;
        const auto info = recordForId(id);
        if (info.isEmpty()) return false;
        const auto &r = m_records.at(info.value("row").toInt());
        return r.writable && !r.inheritedTrash && !r.revision.isEmpty() &&
            ((operation == "trash" && !r.trashed) || ((operation == "restore" || operation == "purge") && r.trashed));
    }
    Q_INVOKABLE QString changeRecordState(const QString &id, const QString &revision, const QString &operation) {
        if (!canManageRecord(id, operation) || qGuiApp->applicationState() != Qt::ApplicationActive ||
            revision.isEmpty() || recordForId(id).value("revision").toString() != revision)
            return "Record changed or is unavailable. No request sent. Refresh first.";
        m_writeId = id; m_lifecycle = operation;
        m_writeBody = QJsonObject{{"id", id}, {"revision", revision}};
        m_writeInProgress = true; m_writeSent = false; m_vaultBusy = true;
        m_vaultMessage = "Checking record before operation..."; emit vaultChanged();
        QTimer::singleShot(0, this, [this]() {
            if (!m_writeInProgress || m_state != "connected") return;
            if (m_apiSession.isEmpty()) openWriteSession();
            else closeApi([this](bool closed) {
                if (closed) openWriteSession();
                else completeWrite(false, QString(), "Previous session close unconfirmed. Refresh first.");
            });
        });
        return {};
    }
    Q_INVOKABLE QVariantMap folderForId(const QString &id) const {
        if (m_state != "connected" || m_vaultBusy) return {};
        for (const auto &f : m_folders) if (f.id == id) return folderMap(f);
        for (const auto &f : m_trashFolders) if (f.id == id) return folderMap(f);
        return {};
    }
    Q_INVOKABLE bool canManageFolder(const QString &id, const QString &operation) const {
        if (!canWrite() || id.isEmpty() || id == rootFolder()) return false;
        const auto f = folderForId(id);
        if (f.isEmpty() || f.value("inheritedTrash").toBool() || f.value("revision").toString().isEmpty()) return false;
        const bool trashed = f.value("trashed").toBool();
        if (operation == "restore" && !validParent(m_folders, id, f.value("parentId").toString())) return false;
        return (!trashed && (operation == "edit" || operation == "trash")) ||
               (trashed && (operation == "restore" || operation == "purge"));
    }
    Q_INVOKABLE QString saveFolder(const QString &id, const QString &revision, const QString &label, const QString &parent) {
        if (!canWrite() || qGuiApp->applicationState() != Qt::ApplicationActive) return "Vault unavailable. Refresh first.";
        if (label.trimmed().isEmpty() || label.size() > 64) return "Enter a folder name (up to 64 characters).";
        if (!validParent(m_folders, id, parent)) return "Invalid parent folder.";
        if (!id.isEmpty() && (!canManageFolder(id, "edit") || folderForId(id).value("revision").toString() != revision)) return "Folder changed. Refresh first.";
        if (id.isEmpty() && !revision.isEmpty()) return "Invalid new folder revision.";
        m_writeId = id; m_lifecycle = id.isEmpty() ? "folder-create" : "folder-edit";
        m_writeBody = QJsonObject{{"label", label}, {"parent", parent}, {"cseType", "none"}, {"hidden", false}};
        if (!id.isEmpty()) { m_writeBody.insert("id", id); m_writeBody.insert("revision", revision); }
        startFolderWrite(); return {};
    }
    Q_INVOKABLE QString changeFolderState(const QString &id, const QString &revision, const QString &operation) {
        if (operation != "trash" && operation != "restore" && operation != "purge") return "Invalid operation.";
        if (!canManageFolder(id, operation) || qGuiApp->applicationState() != Qt::ApplicationActive || folderForId(id).value("revision").toString() != revision)
            return "Folder changed or unavailable. No request sent. Refresh first.";
        m_writeId = id; m_lifecycle = "folder-" + operation;
        m_writeBody = QJsonObject{{"id", id}, {"revision", revision}};
        startFolderWrite(); return {};
    }
    Q_INVOKABLE QVariantMap tagForId(const QString &id) const {
        if (m_state != "connected" || m_vaultBusy || id.isEmpty()) return {};
        for (const auto &t : m_tags) if (t.id == id) return tagMap(t);
        for (const auto &t : m_trashTags) if (t.id == id) return tagMap(t);
        return {};
    }
    Q_INVOKABLE bool canManageTag(const QString &id, const QString &operation) const {
        if (!canWrite()) return false;
        const auto t = tagForId(id);
        if (t.isEmpty() || t.value("revision").toString().isEmpty()) return false;
        const bool trashed = t.value("trashed").toBool();
        return (!trashed && (operation == "edit" || operation == "trash")) ||
               (trashed && (operation == "restore" || operation == "purge"));
    }
    Q_INVOKABLE QString saveTag(const QString &id, const QString &revision, const QString &label, const QString &color) {
        if (!canWrite() || qGuiApp->applicationState() != Qt::ApplicationActive) return "Vault unavailable. Refresh first.";
        if (label.trimmed().isEmpty() || label.size() > 64 || !validTagColor(color)) return "Enter a tag name and a valid #RRGGBB color.";
        if (!id.isEmpty() && (!canManageTag(id, "edit") || tagForId(id).value("revision").toString() != revision)) return "Tag changed. Refresh first.";
        if (id.isEmpty() && !revision.isEmpty()) return "Invalid new tag revision.";
        m_writeId = id; m_lifecycle = id.isEmpty() ? "tag-create" : "tag-edit";
        m_writeBody = QJsonObject{{"label", label}, {"color", color}, {"cseType", "none"}, {"hidden", false}};
        if (!id.isEmpty()) { m_writeBody.insert("id", id); m_writeBody.insert("revision", revision); }
        startTagWrite(); return {};
    }
    Q_INVOKABLE QString changeTagState(const QString &id, const QString &revision, const QString &operation) {
        if (operation != "trash" && operation != "restore" && operation != "purge") return "Invalid operation.";
        if (!canManageTag(id, operation) || qGuiApp->applicationState() != Qt::ApplicationActive || tagForId(id).value("revision").toString() != revision)
            return "Tag changed or unavailable. No request sent. Refresh first.";
        m_writeId = id; m_lifecycle = "tag-" + operation;
        m_writeBody = QJsonObject{{"id", id}, {"revision", revision}};
        startTagWrite(); return {};
    }
    Q_INVOKABLE QVariantMap editRecord(const QString &id) const {
        if (!canEditRecord(id)) return {};
        const auto info = recordForId(id);
        const auto &r = m_records.at(info.value("row").toInt());
        QVariantMap result = info;
        result.insert("revision", r.revision);
        result.insert("password", r.password);
        result.insert("notes", r.notes);
        return result;
    }
    Q_INVOKABLE bool validRecordUrl(const QString &url) const { return FnpWrite::validRecordUrl(url); }
    // Writes require valid credentials and a loaded vault.
    Q_INVOKABLE QString saveRecord(const QString &id, const QString &revision,
                                    const QString &label, const QString &username,
                                    const QString &password, const QString &url,
                                    const QString &notes, bool favorite,
                                    const QString &folder, const QVariantList &selectedTags) {
        if (!canWrite() || qGuiApp->applicationState() != Qt::ApplicationActive) return "Vault unavailable. Unlock, dismiss any warning, or refresh first.";
        if (label.trimmed().isEmpty() || password.isEmpty()) return "Title and password are required.";
        if (label.size() > 64 || username.size() > 64 || password.size() > 256 || url.size() > 2048 || notes.size() > 4096)
            return "One or more fields exceed the API length limits.";
        if (!validRecordUrl(url)) return "Enter a valid URL.";
        const QString root = QStringLiteral("00000000-0000-0000-0000-000000000000");
        bool folderKnown = folder == root;
        for (const auto &f : m_folders) if (f.id == folder) folderKnown = true;
        if (!folderKnown) return "Folder unavailable. Refresh before editing.";
        QStringList tagIds;
        for (const auto &v : selectedTags) {
            const QString tag = v.toString(); bool known = false;
            for (const auto &t : m_tags) if (t.id == tag) known = true;
            if (!known || tagIds.contains(tag)) return "Invalid tag selection. Refresh before editing.";
            tagIds.append(tag);
        }
        QJsonObject body{{"label", label}, {"username", username}, {"password", password}, {"url", url}, {"notes", notes},
                         {"favorite", favorite}, {"folder", folder}, {"cseType", "none"}, {"hidden", false},
                         {"hash", QString::fromLatin1(QCryptographicHash::hash(password.toUtf8(), QCryptographicHash::Sha1).toHex())}};
        QJsonArray tagArray;
        for (const auto &tag : tagIds) tagArray.append(tag);
        m_expectedTags.clear(); m_preservedTrashTags.clear();
        if (!id.isEmpty()) {
            if (!canEditRecord(id)) return "This record cannot be edited in this build.";
            const auto info = recordForId(id);
            const auto &r = m_records.at(info.value("row").toInt());
            if (revision.isEmpty() || revision != r.revision) return "Record changed. Cancel and refresh before editing.";
            body.insert("id", id); body.insert("revision", revision);
            body.insert("customFields", r.customFields);
            body.insert("edited", double(password == r.password ? r.edited : (QDateTime::currentMSecsSinceEpoch() / 1000)));
            m_expectedTags = r.tagIds;
            // API contract clarified in https://github.com/marius-wieschollek/passwords/issues/836:
            // omitted/[] leaves relations unchanged; [""] removes every tag.
            if (!sameTags(r.tagIds, tagIds)) {
                if (tagIds.isEmpty()) tagArray.append(QStringLiteral(""));
                body.insert("tags", tagArray);
            }
        } else {
            if (!revision.isEmpty()) return "Invalid new record revision.";
            body.insert("customFields", QStringLiteral("[]"));
            body.insert("edited", double((QDateTime::currentMSecsSinceEpoch() / 1000)));
            body.insert("tags", tagArray);
        }
        m_writeId = id; m_writeBody = body; m_requestedTags = tagIds; m_writeInProgress = true; m_writeSent = false;
        m_writeWarning.clear(); m_vaultBusy = true; m_vaultMessage = "Saving password..."; emit vaultChanged();
        // Defer start so QML can finish the submit handler before any result is emitted.
        QTimer::singleShot(0, this, [this]() {
            if (!m_writeInProgress || m_state != "connected") return;
            if (m_apiSession.isEmpty()) openWriteSession();
            else closeApi([this](bool closed) {
                if (closed) openWriteSession();
                else completeWrite(false, QString(), "Previous session close unconfirmed. Cancel and refresh.");
            });
        });
        return QString();
    }
    QString vaultMessage() const { return m_vaultMessage; }
    int recordCount() const { int count = 0; for (const auto &r : m_records) if (!r.trashed && !r.inheritedTrash) ++count; return count; }
    bool descending() const { return m_descending; }
    void setDescending(bool value) {
        if (m_descending == value) return;
        m_descending = value;
        QSettings settings(viewSettingsPath(), QSettings::IniFormat);
        settings.setFallbacksEnabled(false);
        settings.setValue("view/descending", value);
        if (!syncViewSettings(settings))
            qWarning() << "Unable to save view preferences:" << settings.status();
        emit sortChanged();
    }
    QVariantList records() const {
        QVariantList out;
        for (int i = 0; i < m_records.size(); ++i) {
            const auto &r = m_records.at(i);
            out.append(QVariantMap{{"row", i}, {"recordId", r.id}, {"label", r.label}, {"username", r.username}, {"url", r.url}, {"favorite", r.favorite}, {"folderId", r.folderId}, {"tagIds", QVariant(r.tagIds)}, {"trashed", r.trashed}, {"inheritedTrash", r.inheritedTrash}, {"revision", r.revision}});
        }
        return out;
    }
    QVariantList folders() const {
        QVariantList out;
        if (m_state != "connected" || m_vaultBusy) return out;
        for (const auto &f : m_folders)
            out.append(folderMap(f));
        return out;
    }
    QVariantList trashFolders() const {
        QVariantList out;
        if (m_state != "connected" || m_vaultBusy) return out;
        for (const auto &f : m_trashFolders) out.append(folderMap(f));
        return out;
    }
    QVariantList tags() const {
        QVariantList out;
        if (m_state != "connected" || m_vaultBusy) return out;
        for (const auto &t : m_tags)
            out.append(tagMap(t));
        return out;
    }
    QVariantList trashTags() const {
        QVariantList out;
        if (m_state != "connected" || m_vaultBusy) return out;
        for (const auto &t : m_trashTags) out.append(tagMap(t));
        return out;
    }
    Q_INVOKABLE QVariantMap recordForId(const QString &id) const {
        if (m_state != "connected" || m_vaultBusy || id.isEmpty()) return {};
        int found = -1;
        for (int i = 0; i < m_records.size(); ++i) {
            if (m_records.at(i).id != id) continue;
            if (found >= 0) return {}; // ambiguous ID: never open a different record
            found = i;
        }
        if (found < 0) return {};
        const auto &r = m_records.at(found);
        return QVariantMap{{"row", found}, {"recordId", r.id}, {"label", r.label},
                           {"username", r.username}, {"url", r.url}, {"favorite", r.favorite}, {"folderId", r.folderId}, {"tagIds", QVariant(r.tagIds)}, {"trashed", r.trashed}, {"inheritedTrash", r.inheritedTrash}, {"revision", r.revision}};
    }
    Q_INVOKABLE QString notesAt(int row) const {
        return m_state == "connected" && !m_vaultBusy && row >= 0 && row < m_records.size() ? m_records.at(row).notes : QString();
    }
    Q_INVOKABLE QString tagsAt(int row) const {
        return m_state == "connected" && !m_vaultBusy && row >= 0 && row < m_records.size() ? m_records.at(row).tags.join(QStringLiteral("\n")) : QString();
    }
    Q_INVOKABLE QString passwordAt(int row) const {
        return m_state == "connected" && !m_vaultBusy && row >= 0 && row < m_records.size() ? m_records.at(row).password : QString();
    }
    Q_INVOKABLE bool copyRecordField(const QString &id, const QString &field) {
        if (qGuiApp->applicationState() != Qt::ApplicationActive) return false;
        const auto record = recordForId(id);
        if (record.isEmpty()) return false;
        const auto &r = m_records.at(record.value("row").toInt());
        QString value;
        if (field == "password") value = r.password;
        else if (field == "username") value = r.username;
        else if (field == "url") value = r.url;
        else return false;
        if (value.isEmpty()) return false;
        copyValue(value);
        return true;
    }
    Q_INVOKABLE QVariantList customFieldsForRecord(const QString &id) const {
        const auto record = recordForId(id);
        if (record.isEmpty()) return {};
        return FnpFields::displayFields(m_records.at(record.value("row").toInt()).customFields);
    }
    Q_INVOKABLE bool copyCustomField(const QString &id, int index) {
        if (qGuiApp->applicationState() != Qt::ApplicationActive) return false;
        const auto record = recordForId(id);
        if (record.isEmpty()) return false;
        const auto field = FnpFields::fieldAt(m_records.at(record.value("row").toInt()).customFields, index);
        const auto value = field.value("value").toString();
        if (value.isEmpty()) return false;
        copyValue(value);
        return true;
    }
    Q_INVOKABLE QString revealCustomField(const QString &id, int index) const {
        if (qGuiApp->applicationState() != Qt::ApplicationActive) return {};
        const auto record = recordForId(id);
        if (record.isEmpty()) return {};
        const auto field = FnpFields::fieldAt(m_records.at(record.value("row").toInt()).customFields, index);
        return field.value("type").toString() == "secret" ? field.value("value").toString() : QString();
    }
    Q_INVOKABLE QString passwordForRecord(const QString &id) const {
        const auto record = recordForId(id);
        return record.isEmpty() ? QString() : passwordAt(record.value("row").toInt());
    }
    Q_INVOKABLE bool openRecordUrl(const QString &id) {
        const auto record = recordForId(id);
        if (record.isEmpty()) return false;
        const QUrl url(record.value("url").toString().trimmed(), QUrl::StrictMode);
        // Never dispatch arbitrary schemes (file:, intent:, javascript:, etc.).
        if (!url.isValid() || url.host().isEmpty() || !url.userInfo().isEmpty() ||
            (url.scheme() != "https" && url.scheme() != "http")) return false;
        return QDesktopServices::openUrl(url);
    }
    Q_INVOKABLE void refresh() {
        if (m_state != "connected" || m_user.isEmpty() || m_user.contains(':') || m_vaultBusy) return;
        clearRecords();
        m_vaultBusy = true; m_vaultMessage = "Opening Passwords session..."; emit vaultChanged();
        if (!m_apiSession.isEmpty()) {
            closeApi([this](bool ok) {
                if (ok) requestApi();
                else finishVault("Previous Passwords session could not be closed. Retry refresh.");
            });
        } else requestApi();
    }
    Q_INVOKABLE void startup() { if (m_state == "initial" || m_state == "readError") readSecret(); }
    Q_INVOKABLE void login(const QString &input) {
        if (m_state != "signedOut") return;
        const QUrl base = normalized(QUrl(input.trimmed(), QUrl::StrictMode));
        if (!valid(base) || base.hasQuery()) { set("signedOut", "Enter a valid HTTPS Nextcloud URL."); return; }
        m_base = base;
        set("working", "Starting browser login...");
        send("POST", endpoint("/index.php/login/v2"), {}, false, false, [this](int code, bool ok, QJsonObject json) {
            if (!ok || code != 200) { failLogin("Login initialization failed", code); return; }
            const QUrl loginUrl(json.value("login").toString(), QUrl::StrictMode);
            const auto poll = json.value("poll").toObject();
            m_poll = QUrl(poll.value("endpoint").toString(), QUrl::StrictMode);
            m_pollToken = poll.value("token").toString();
            if (!sameOrigin(m_base, loginUrl) || !sameOrigin(m_base, m_poll) || m_pollToken.isEmpty()) { failLogin("Invalid login response", 0); return; }
            if (m_screenOff || m_tkLocked) {
                failLogin("Login interrupted by device lock.", 0);
                return;
            }
            if (!QDesktopServices::openUrl(loginUrl)) { failLogin("Could not open browser", 0); return; }
            m_deadline.start();
            set("polling", "In the browser, sign in and grant access. Then return here.");
            schedulePoll();
        });
    }
    Q_INVOKABLE void retryStore() { if (m_state == "storeError") storeSecret(); }
    Q_INVOKABLE void setupPin(const QString &pin, const QString &confirmation) {
        if (m_state != "pinSetup" || m_token.isEmpty() ||
            qGuiApp->applicationState() != Qt::ApplicationActive ||
            m_screenOff || m_tkLocked) return;
        if (pin != confirmation) { set("pinSetup", "PINs do not match."); return; }
        if (!validPinText(pin)) { set("pinSetup", "Enter exactly six digits."); return; }
        FnpPin::Pepper pepper{};
        FnpPin::Bytes encrypted;
        QByteArray json = QJsonDocument(QJsonObject{{"server",m_base.toString(QUrl::FullyEncoded)}, {"user",m_user}, {"token",m_token}}).toJson(QJsonDocument::Compact);
        FnpPin::Bytes plain(json.begin(), json.end());
        sodium_memzero(json.data(), size_t(json.size())); json.clear();
        std::string digits = pin.toStdString();
        const bool ok = FnpPin::newPepper(pepper) && FnpPin::seal(digits, pepper, plain, encrypted);
        sodium_memzero(&digits[0], digits.size()); FnpPin::wipe(plain);
        if (!ok) { FnpPin::wipe(pepper); FnpPin::wipe(encrypted); set("pinSetup", "Encryption failed. No new credentials saved. Try again."); return; }
        // Store encrypted credentials under a new ID before deleting legacy credentials.
        QJsonObject wrapper{{"format", QStringLiteral("fnp-pin-v1")},
                            {"pepper", QString::fromLatin1(QByteArray(reinterpret_cast<const char*>(pepper.data()), int(pepper.size())).toBase64())},
                            {"envelope", QString::fromLatin1(QByteArray(reinterpret_cast<const char*>(encrypted.data()), int(encrypted.size())).toBase64())}};
        FnpPin::wipe(pepper); FnpPin::wipe(encrypted);
        writeSecret(QJsonDocument(wrapper).toJson(QJsonDocument::Compact));
    }
    Q_INVOKABLE void unlockPin(const QString &pin) {
        if (m_state != "locked" || m_pinWaiting || qGuiApp->applicationState() != Qt::ApplicationActive || m_screenOff || m_tkLocked) return;
        if (!validPinText(pin)) { set("locked", "Enter exactly six digits."); return; }
        // Charge the attempt before decryption, as in FelisAuth.
        m_failedPins = std::min(m_failedPins + 1, 6);
        const int delay = std::min(60, 1 << m_failedPins);
        m_retryUntil = QDateTime::currentMSecsSinceEpoch() + delay * 1000LL;
        if (!persistPinWait()) { pinPersistenceError(); return; }
        FnpPin::Bytes plain;
        std::string digits = pin.toStdString();
        const bool ok = FnpPin::open(digits, m_pepper, m_envelope, plain);
        sodium_memzero(&digits[0], digits.size());
        if (!ok) {
            FnpPin::wipe(plain);
            // Keep the full delay after the expensive verification.
            m_retryUntil = QDateTime::currentMSecsSinceEpoch() + delay * 1000LL;
            if (!persistPinWait()) { pinPersistenceError(); return; }
            updatePinWait();
            return;
        }
        QByteArray json(reinterpret_cast<const char*>(plain.data()), int(plain.size()));
        FnpPin::wipe(plain);
        const bool validSession = loadSession(QJsonDocument::fromJson(json).object());
        sodium_memzero(json.data(), size_t(json.size())); json.clear();
        if (!validSession) { forgetToken(); set("readError", "Encrypted session is invalid; it was not overwritten."); return; }
        if (!resetPinWait()) { pinPersistenceError(); return; }
        connected("PIN verified. Session restored.");
    }
    Q_INVOKABLE void lockNow() {
        // Clear even when a previous background lock already closed the vault.
        clearCopied();
        lockVault();
    }
private:
    void lockVault() {
        if (m_state != "connected") {
            protectTransition();
            return;
        }
        emit aboutToLock();
        if (m_writeInProgress) {
            m_writeWarning = m_writeSent ? "Locked during a write. Result unknown; check the server before making another change." : "Locked before the write was sent. Unsaved changes were discarded.";
            clearWrite();
        }
        m_backgroundTimer.stop(); m_backgroundSince = 0;
        ++m_apiGeneration;
        if (m_apiReply) { auto reply = m_apiReply; m_apiReply.clear(); reply->abort(); }
        // Best effort close of a known session; its late response cannot restore records.
        if (!m_apiSession.isEmpty()) { closeApi([](bool) {}); ++m_apiGeneration; m_apiReply.clear(); }
        m_apiSession.clear(); m_vaultBusy = false; m_vaultMessage.clear();
        forgetToken(); m_user.clear(); m_base = QUrl();
        clearRecords();
        m_network.clearAccessCache();
        set("locked", "Enter your six-digit PIN."); updatePinWait();
    }
public:
    Q_INVOKABLE void resetLocked() {
        if (m_state != "locked" || m_pinWaiting) return;
        wipePinMaterial(); deleteSecret();
    }
    Q_INVOKABLE void logout() {
        if (m_state != "connected" && m_state != "storeError" && m_state != "revokeError" && m_state != "pinSetup") return;
        if (m_token.isEmpty() || m_vaultBusy) return;
        clearRecords();
        clearCopied();
        if (!m_apiSession.isEmpty()) {
            m_vaultBusy = true; m_vaultMessage = "Closing Passwords session..."; emit vaultChanged();
            closeApi([this](bool ok) {
                m_vaultBusy = false; emit vaultChanged();
                if (ok) logout();
                else finishVault("Session close unconfirmed. Retry sign out; if necessary revoke manually on Nextcloud.");
            });
            return;
        }
        set("working", "Revoking app password on Nextcloud...");
        send("DELETE", endpoint("/ocs/v2.php/core/apppassword?format=json"), {}, true, true,
             [this](int code, bool ok, QJsonObject json) {
            const auto meta = json.value("ocs").toObject().value("meta").toObject();
            if (!ok || code != 200 || meta.value("status").toString() != "ok") {
                if (m_token.isEmpty()) {
                    recoverInterruptedToken();
                    return;
                }
                set("revokeError", QString("Revocation unconfirmed (HTTP %1). Retry or revoke manually in Nextcloud security settings.").arg(code)); return;
            }
            forgetToken();
            m_warnIfNoSecret = false;
            if (m_stored || m_storeAttempted) deleteSecret();
            else clearSession();
        });
    }
    Q_INVOKABLE void retryDelete() { if (m_state == "deleteError") deleteSecret(); }
signals:
    void changed();
    void vaultChanged();
    void sortChanged();
    void soundEnabledChanged();
    void copySoundRequested();
    void aboutToLock();
    void clearPinEntry();
    void vaultLoadCompleted(bool success);
    void writeCompleted(bool success, QString savedId, QString message);
    void lifecycleCompleted(bool success, QString operation, QString message);
private slots:
    void displayChanged(const QString &value) {
        ++m_displayGeneration;
        m_displayKnown = value == "on" || value == "dim" || value == "off";
        m_screenOff = value == "off" || !m_displayKnown;
        if (m_screenOff) {
            emit clearPinEntry();
            lockNow();
        }
    }
    void tkChanged(const QString &value) {
        ++m_tkGeneration;
        m_tkKnown = !value.isEmpty();
        m_tkLocked = value != "unlocked" && value != "silent-unlocked";
        if (m_tkLocked) {
            emit clearPinEntry();
            lockNow();
        }
    }
private:
    void queryMce(const QString &method, bool display) {
        const quint64 generation = display ? m_displayGeneration : m_tkGeneration;
        auto msg = QDBusMessage::createMethodCall("com.nokia.mce", "/com/nokia/mce/request", "com.nokia.mce.request", method);
        auto *watch = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(msg, 3000), this);
        connect(watch, &QDBusPendingCallWatcher::finished, this, [this, watch, display, generation]() {
            QDBusPendingReply<QString> result = *watch;
            if (generation == (display ? m_displayGeneration : m_tkGeneration)) {
                if (!result.isError()) { if (display) displayChanged(result.value()); else tkChanged(result.value()); }
                else {
                    if (display) m_displayKnown = false; else m_tkKnown = false;
                    clearCopied();
                    if (qGuiApp->applicationState() != Qt::ApplicationActive) lockNow();
                }
            }
            watch->deleteLater();
        });
    }
    bool monitorReady() const { return m_displaySubscribed && m_tkSubscribed && m_displayKnown && m_tkKnown; }
    void applicationStateChanged(Qt::ApplicationState state) {
        if (state != Qt::ApplicationActive)
            emit clearPinEntry();

        if (state == Qt::ApplicationActive) {
            m_backgroundTimer.stop();
            const qint64 now = QDateTime::currentMSecsSinceEpoch();
            if (m_backgroundSince) {
                if (now < m_backgroundSince || !monitorReady() || m_screenOff || m_tkLocked) lockNow();
                else if (now - m_backgroundSince >= qint64(m_lockSeconds)*1000) lockVault();
            }
            m_backgroundSince = 0;
            queryMce("get_display_status", true); queryMce("get_tklock_mode", false);
            if (m_state == "locked") updatePinWait();
        } else if (m_state == "connected" ||
                   !m_token.isEmpty()) {
            if (!m_backgroundSince) m_backgroundSince = QDateTime::currentMSecsSinceEpoch();
            if (!monitorReady() || m_screenOff || m_tkLocked) lockNow();
            else if (m_lockSeconds == 0) lockVault();
            else if (!m_backgroundTimer.isActive()) m_backgroundTimer.start(m_lockSeconds * 1000);
        } else if (!monitorReady() || m_screenOff || m_tkLocked) {
            clearCopied();
        }
    }
    void connected(const QString &message) {
        m_warnIfNoSecret = false;

        if (m_token.isEmpty() || m_screenOff || m_tkLocked) {
            forgetToken();
            m_user.clear();
            m_base = QUrl();
            m_network.clearAccessCache();
            set("locked", "Enter your six-digit PIN.");
            updatePinWait();
            return;
        }

        set("connected", message);
        if (m_screenOff || m_tkLocked) { lockNow(); return; }
        applicationStateChanged(qGuiApp->applicationState());
        if (m_state == "connected") refresh();
    }
    bool persistPinWait() {
        QSettings settings(viewSettingsPath(), QSettings::IniFormat);
        settings.setFallbacksEnabled(false);
        settings.sync();
        if (settings.status() != QSettings::NoError) return false;
        settings.setValue("security/failedPins", m_failedPins);
        settings.setValue("security/retryUntil", m_retryUntil);
        return syncViewSettings(settings);
    }
    bool resetPinWait() {
        const int previousFailures = m_failedPins;
        const qint64 previousDeadline = m_retryUntil;
        m_failedPins = 0; m_retryUntil = 0;
        if (!persistPinWait()) {
            m_failedPins = previousFailures; m_retryUntil = previousDeadline;
            qWarning() << "PIN delay reset persistence failed";
            return false;
        }
        m_pinTimer.stop(); m_pinWaiting = false;
        return true;
    }
    void pinPersistenceError() {
        m_pinTimer.stop();
        forgetToken(); m_user.clear(); m_base = QUrl();
        wipePinMaterial(); m_network.clearAccessCache();
        set("readError", "Cannot persist PIN attempt limit. Retry secure storage.");
    }
    void updatePinWait() {
        m_pinTimer.stop();
        const qint64 remaining = m_retryUntil - QDateTime::currentMSecsSinceEpoch();
        m_pinWaiting = remaining > 0;
        if (m_pinWaiting) {
            const int ms = int(qMin<qint64>(60000, remaining));
            if (m_state == "locked") set("locked", QString("Incorrect PIN or damaged credentials. Retry in %1 s.").arg((ms+999)/1000));
            m_pinTimer.start(ms);
        } else if (m_state == "locked") set("locked", "Enter your six-digit PIN.");
        else emit changed();
    }

    static bool validPinText(const QString &pin) {
        if (pin.size() != 6) return false;
        for (const QChar ch : pin) if (ch.unicode() < '0' || ch.unicode() > '9') return false;
        return true;
    }
    void forgetToken() { m_token.fill(QChar(0)); m_token.clear(); }
    void forgetPollToken() { m_pollToken.fill(QChar(0)); m_pollToken.clear(); }
    void wipePinMaterial() { FnpPin::wipe(m_pepper); FnpPin::wipe(m_envelope); }
    bool loadSession(const QJsonObject &obj) {
        m_base = normalized(QUrl(obj.value("server").toString(), QUrl::StrictMode));
        m_user = obj.value("user").toString(); m_token = obj.value("token").toString();
        return valid(m_base) && !m_base.hasQuery() && !m_user.isEmpty() && !m_user.contains(':') && !m_token.isEmpty();
    }
    static bool valid(const QUrl &url) {
        return url.isValid() && url.scheme().compare("https", Qt::CaseInsensitive) == 0 && !url.host().isEmpty()
            && url.userInfo().isEmpty() && !url.authority().contains('@') && !url.hasFragment();
    }
    static QUrl normalized(QUrl url) {
        QString path = url.path(); while (path.endsWith('/')) path.chop(1); url.setPath(path); return url;
    }
    static bool sameOrigin(const QUrl &a, const QUrl &b) {
        return valid(a) && valid(b) && a.host().compare(b.host(), Qt::CaseInsensitive) == 0 && a.port(443) == b.port(443);
    }
    QUrl endpoint(const QString &suffix) const { return QUrl(m_base.toString(QUrl::FullyEncoded) + suffix, QUrl::StrictMode); }
    bool tokenTransition() const {
        return m_state == "pinSetup" ||
               m_state == "storeError" ||
               m_state == "revokeError";
    }

    void recoverInterruptedToken() {
        forgetToken();
        m_user.clear();
        m_base = QUrl();
        m_network.clearAccessCache();

        if (m_stored || m_storeAttempted) {
            m_warnIfNoSecret = true;
            wipePinMaterial();
            set("readError",
                "Login interrupted by device lock. Retry secure storage. "
                "Check Nextcloud security settings for unused app passwords.");
        } else {
            clearSession();
            set("signedOut",
                "Login interrupted by device lock. "
                "Check Nextcloud security settings for unused app passwords.");
        }
    }

    void protectTransition() {
        if (m_token.isEmpty()) return;

        m_backgroundTimer.stop();
        m_backgroundSince = 0;

        if (m_state == "working") {
            // Let outstanding storage/revocation callbacks finish,
            // but do not retain plaintext credentials.
            forgetToken();
            m_network.clearAccessCache();
            return;
        }

        if (m_state == "pinSetup" &&
            !m_stored && !m_storeAttempted && !m_vaultBusy) {
            // Best-effort revocation of newly issued credentials.
            logout();
            forgetToken();
            m_network.clearAccessCache();
            return;
        }

        recoverInterruptedToken();
    }

    void set(const QString &state, const QString &message) {
        m_state = state;
        m_message = message;

        if (tokenTransition() && !m_token.isEmpty() &&
            (m_screenOff || m_tkLocked)) {
            protectTransition();
            return;
        }

        emit changed();

        if (tokenTransition() && !m_token.isEmpty() &&
            qGuiApp->applicationState() != Qt::ApplicationActive)
            applicationStateChanged(qGuiApp->applicationState());
    }
    void clearSession() {
        m_backgroundTimer.stop();
        m_backgroundSince = 0;
        m_network.clearAccessCache();
        clearWrite(); m_writeWarning.clear();
        clearRecords(); clearCopied(); m_apiSession.clear(); m_vaultBusy = false; m_vaultMessage.clear(); emit vaultChanged();
        forgetToken(); wipePinMaterial(); resetPinWait(); m_user.clear(); m_base = QUrl(); m_poll = QUrl(); forgetPollToken();
        m_stored = false; m_storeAttempted = false; m_usingLegacy = false;
        const bool warn = m_warnIfNoSecret;
        m_warnIfNoSecret = false;
        set("signedOut", warn
            ? "Check Nextcloud security settings for unused app passwords."
            : "Not connected.");
    }
    void failLogin(const QString &message, int code) {
        forgetPollToken(); m_poll = QUrl();
        set("signedOut", code ? QString("%1 (HTTP %2)").arg(message).arg(code) : message);
    }
    using Response = std::function<void(int, bool, QJsonObject)>;
    void send(const QByteArray &method, const QUrl &url, const QByteArray &body, bool auth, bool ocs, Response callback) {
        if (!sameOrigin(m_base, url)) { callback(0, false, {}); return; }
        QNetworkRequest request(url);
        request.setAttribute(QNetworkRequest::FollowRedirectsAttribute, false);
        request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
        request.setAttribute(QNetworkRequest::CacheSaveControlAttribute, false);
        request.setRawHeader("Accept", "application/json");
        request.setRawHeader("User-Agent", "FelisNextPassw/1.0.0-1");
        if (auth) request.setRawHeader("Authorization", "Basic " + (m_user + ":" + m_token).toUtf8().toBase64());
        if (ocs) request.setRawHeader("OCS-APIRequest", "true");
        QNetworkReply *reply;
        if (method == "POST") {
            request.setHeader(QNetworkRequest::ContentTypeHeader, "application/x-www-form-urlencoded");
            reply = m_network.post(request, body);
        } else reply = m_network.deleteResource(request);
        QTimer::singleShot(20000, reply, [reply]() { if (!reply->isFinished()) reply->abort(); });
        FnpNetwork::readBoundedReply(reply, this, FnpNetwork::LoginResponseLimit,
            [reply, callback](bool oversized, const QByteArray &body) {
            if (oversized) {
                qWarning() << "Login/OCS response size limit exceeded";
                reply->deleteLater(); callback(0, false, {}); return;
            }
            const int code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const bool ok = reply->error() == QNetworkReply::NoError;
            QJsonParseError error;
            const QJsonDocument doc = QJsonDocument::fromJson(body, &error);
            const auto object = error.error == QJsonParseError::NoError && doc.isObject() ? doc.object() : QJsonObject();
            reply->deleteLater(); callback(code, ok, object);
        });
    }
    void schedulePoll() { QTimer::singleShot(3000, this, [this]() { poll(); }); }
    void poll() {
        if (m_state != "polling") return;
        if (m_deadline.elapsed() > 600000) { failLogin("Login timed out. Check Nextcloud security settings for unused app passwords.", 0); return; }
        if (m_screenOff || m_tkLocked ||
            qGuiApp->applicationState() != Qt::ApplicationActive) {
            schedulePoll();
            return;
        }
        QByteArray data = "token=" + QUrl::toPercentEncoding(m_pollToken);
        send("POST", m_poll, data, false, false, [this](int code, bool ok, QJsonObject json) {
            if (m_state != "polling") return;
            if (code == 404) { schedulePoll(); return; }
            if (!ok || code != 200) { failLogin("Polling failed. Check Nextcloud security settings for unused app passwords.", code); return; }
            const QUrl returned = normalized(QUrl(json.value("server").toString(), QUrl::StrictMode));
            forgetPollToken(); m_poll = QUrl();
            if (!sameOrigin(m_base, returned) || returned.hasQuery() || returned.path() != m_base.path()) { failLogin("Unexpected server URL; check Nextcloud security settings", 0); return; }
            m_user = json.value("loginName").toString(); m_token = json.value("appPassword").toString();
            if (m_user.isEmpty() || m_token.isEmpty() || m_user.contains(':')) { forgetToken(); m_user.clear(); failLogin("Invalid credentials response", 0); return; }
            storeSecret();
        });
    }
    static Secret::Identifier identifier(bool legacy = false) {
        return Secret::Identifier(legacy ? QStringLiteral("FelisNextPassw/session") : QStringLiteral("FelisNextPassw/session-pin-v2"), QString(), QStringLiteral("org.sailfishos.secrets.plugin.storage.sqlite"));
    }
    using DeleteResult = std::function<void(bool,int)>;
    void removeSecret(bool legacy, DeleteResult callback) {
        auto *r = new DeleteSecretRequest(this); r->setManager(&m_manager); r->setIdentifier(identifier(legacy)); r->setUserInteractionMode(SecretManager::SystemInteraction);
        connect(r, &Request::statusChanged, this, [r,callback]() {
            if (r->status() != Request::Finished) return;
            const auto result = r->result();
            const bool ok = result.code() == Result::Succeeded || result.errorCode() == Result::InvalidSecretError;
            r->deleteLater(); callback(ok, int(result.errorCode()));
        }); r->startRequest();
    }
    bool unpackEnvelope(const QJsonObject &obj) {
        wipePinMaterial();
        QByteArray pepper = QByteArray::fromBase64(obj.value("pepper").toString().toLatin1());
        const QByteArray envelope = QByteArray::fromBase64(obj.value("envelope").toString().toLatin1());
        const bool valid = obj.value("format").toString() == "fnp-pin-v1" && pepper.size() == int(m_pepper.size()) && envelope.size() >= 65 && envelope.size() <= 65600;
        if (valid) { std::copy(pepper.begin(), pepper.end(), m_pepper.begin()); m_envelope.assign(envelope.begin(), envelope.end()); }
        if (!pepper.isEmpty()) sodium_memzero(pepper.data(), size_t(pepper.size()));
        return valid;
    }
    void readSecret(bool legacy = false) {
        set("working", "Opening secure storage...");
        auto *r = new StoredSecretRequest(this); r->setManager(&m_manager); r->setIdentifier(identifier(legacy)); r->setUserInteractionMode(SecretManager::SystemInteraction);
        connect(r, &Request::statusChanged, this, [this, r, legacy]() {
            if (r->status() != Request::Finished) return;
            const auto result = r->result();
            if (result.code() == Result::Succeeded) {
                const auto obj = QJsonDocument::fromJson(r->secret().data()).object();
                m_stored = true; m_usingLegacy = legacy;
                wipePinMaterial(); forgetToken();
                if (obj.value("format").toString() == "fnp-pin-v1") {
                    if (!unpackEnvelope(obj)) set("readError", "Invalid encrypted session; not overwritten.");
                    else if (legacy) { set("locked", "Enter your six-digit PIN."); updatePinWait(); }
                    else {
                        // Recovery after interrupted migration: no vault access until legacy is gone.
                        removeSecret(true, [this](bool ok, int code) {
                            if (!ok) { wipePinMaterial(); set("readError", QString("Legacy credential cleanup failed (%1). Retry secure storage.").arg(code)); return; }
                            set("locked", "Enter your six-digit PIN."); updatePinWait();
                        });
                    }
                } else if (legacy && !obj.contains("format") && loadSession(obj)) {
                    set("pinSetup", "Protect the saved login with a new PIN.");
                } else {
                    forgetToken(); m_user.clear(); m_base = QUrl();
                    set("readError", "Stored session invalid. Not overwritten.");
                }
            } else if (result.errorCode() == Result::InvalidSecretError) {
                if (!legacy) readSecret(true); else clearSession();
            } else set("readError", QString("Secure storage read failed (error %1). Retry; existing session was not overwritten.").arg(int(result.errorCode())));
            r->deleteLater();
        }); r->startRequest();
    }
    void storeSecret() { set("pinSetup", "Create a six-digit PIN to protect your login."); }
    void writeSecret(const QByteArray &payload) {
        if (!unpackEnvelope(QJsonDocument::fromJson(payload).object())) { set("pinSetup", "Invalid encrypted payload."); return; }
        m_storeAttempted = true;
        set("working", "Saving session in secure storage...");
        auto *r = new StoreSecretRequest(this); r->setManager(&m_manager);
        Secret secret(identifier()); secret.setType(Secret::TypeBlob); secret.setData(payload);
        r->setSecretStorageType(StoreSecretRequest::StandaloneDeviceLockSecret);
        r->setDeviceLockUnlockSemantic(SecretManager::DeviceLockKeepUnlocked);
        r->setAccessControlMode(SecretManager::OwnerOnlyMode);
        r->setEncryptionPluginName(QStringLiteral("org.sailfishos.secrets.plugin.encryption.openssl"));
        r->setUserInteractionMode(SecretManager::SystemInteraction); r->setSecret(secret);
        connect(r, &Request::statusChanged, this, [this,r,payload]() {
            if (r->status() != Request::Finished) return;
            if (r->result().code() == Result::Succeeded) {
                m_stored = true;
                // Verify the exact new payload before deleting the old credentials.
                auto *verify = new StoredSecretRequest(this);
                verify->setManager(&m_manager); verify->setIdentifier(identifier());
                verify->setUserInteractionMode(SecretManager::SystemInteraction);
                connect(verify, &Request::statusChanged, this, [this,verify,payload]() {
                    if (verify->status() != Request::Finished) return;
                    const bool verified = verify->result().code() == Result::Succeeded && verify->secret().data() == payload;
                    verify->deleteLater();
                    if (!verified) { forgetToken(); wipePinMaterial(); set("readError", "Encrypted login read-back failed. Legacy credentials were not deleted. Retry secure storage."); return; }
                    if (m_usingLegacy) removeSecret(true, [this](bool ok, int code) {
                        if (!ok) { forgetToken(); wipePinMaterial(); set("readError", QString("Encrypted login saved; legacy cleanup failed (%1). Retry secure storage.").arg(code)); return; }
                        m_usingLegacy = false;
                        if (!resetPinWait()) { pinPersistenceError(); return; }
                        connected("PIN-protected session saved.");
                    });
                    else {
                        if (!resetPinWait()) { pinPersistenceError(); return; }
                        connected("PIN-protected session saved.");
                    }
                }); verify->startRequest();
            } else if (r->result().errorCode() == Result::SecretAlreadyExistsError) {
                forgetToken(); wipePinMaterial(); set("readError", "Encrypted login already exists. Retry secure storage; nothing overwritten.");
            } else {
                wipePinMaterial();
                if (m_token.isEmpty()) recoverInterruptedToken();
                else set("storeError", QString("Secure storage write failed (error %1). Retry or revoke app password.").arg(int(r->result().errorCode())));
            }
            r->deleteLater();
        }); r->startRequest();
    }
    void deleteSecret() {
        set("working", "Removing local credentials...");
        // Delete legacy first, so an interrupted reset cannot resurrect plaintext.
        removeSecret(true, [this](bool ok, int code) {
            if (!ok) { set("deleteError", QString("Legacy credential deletion failed (%1). Retry.").arg(code)); return; }
            removeSecret(false, [this](bool ok, int code) {
                if (ok) clearSession();
                else set("deleteError", QString("Local credential deletion failed (%1). Retry.").arg(code));
            });
        });
    }
    struct Record { QString id, label, username, url, password, notes; bool favorite; QStringList tags; QString folderId; QStringList tagIds; QString revision, customFields; qint64 edited; bool writable; bool trashed; bool inheritedTrash; };
    struct Folder { QString id, label, parentId, revision; bool trashed; bool inheritedTrash; };
    QVector<Folder> m_folders, m_pendingFolders, m_trashFolders, m_pendingTrashFolders;
    static QString rootFolder() { return QStringLiteral("00000000-0000-0000-0000-000000000000"); }
    static QVariantMap folderMap(const Folder &f) {
        return {{"id", f.id}, {"label", f.label}, {"parentId", f.parentId}, {"revision", f.revision}, {"trashed", f.trashed}, {"inheritedTrash", f.inheritedTrash}, {"isFolder", true}};
    }
    static bool validParent(const QVector<Folder> &folders, const QString &id, QString parent) {
        QStringList seen;
        while (parent != rootFolder()) {
            if (parent.isEmpty() || parent == id || seen.contains(parent)) return false;
            seen.append(parent);
            bool found = false;
            for (const auto &f : folders) if (f.id == parent && !f.trashed) { parent = f.parentId; found = true; break; }
            if (!found) return false;
        }
        return true;
    }
    static bool parseFolders(const QJsonDocument &doc, bool trash, QVector<Folder> &out) {
        if (!doc.isArray()) return false;
        for (const auto &value : doc.array()) {
            const auto o = value.toObject();
            const QString id = o.value("id").toString();
            if (!value.isObject() || id.isEmpty()) return false;
            if (id == rootFolder()) { if (trash) return false; continue; }
            if (!o.value("label").isString() || !o.value("parent").isString() || o.value("parent").toString().isEmpty() ||
                o.value("hidden") != QJsonValue(false) || o.value("trashed") != QJsonValue(trash) || o.value("cseType").toString() != "none" ||
                !o.value("revision").isString() || o.value("revision").toString().isEmpty()) return false;
            for (const auto &f : out) if (f.id == id) return false;
            out.append(Folder{id, o.value("label").toString(), o.value("parent").toString(), o.value("revision").toString(), trash, false});
        }
        return true;
    }
    static bool ordinaryFolder(const QJsonObject &o, bool trash) {
        return o.value("id").isString() && !o.value("id").toString().isEmpty() && o.value("id").toString() != rootFolder() &&
            o.value("label").isString() && o.value("parent").isString() && o.value("revision").isString() && !o.value("revision").toString().isEmpty() &&
            o.value("hidden") == QJsonValue(false) && o.value("trashed") == QJsonValue(trash) && o.value("cseType").toString() == "none" && o.value("favorite").isBool();
    }
    void startFolderWrite() {
        m_writeInProgress = true; m_writeSent = false; m_vaultBusy = true;
        m_vaultMessage = "Checking folder before operation..."; emit vaultChanged();
        QTimer::singleShot(0, this, [this]() {
            if (!m_writeInProgress || m_state != "connected") return;
            if (m_apiSession.isEmpty()) openWriteSession();
            else closeApi([this](bool closed) {
                if (closed) openWriteSession();
                else completeWrite(false, {}, "Previous session close unconfirmed. Refresh first.");
            });
        });
    }
    void checkFolderWrite() {
        // Refresh parent graph before any mutation; do not rely on stale UI topology.
        api("folder/list", true, [this](int, bool ok, QJsonDocument doc) {
            QVector<Folder> live;
            if (!ok || !parseFolders(doc, false, live) || qGuiApp->applicationState() != Qt::ApplicationActive) {
                endWrite(false, {}, "Folder hierarchy unavailable. No request sent."); return;
            }
            if (m_lifecycle == "folder-create" || m_lifecycle == "folder-edit") {
                if (!validParent(live, m_writeId, m_writeBody.value("parent").toString())) {
                    endWrite(false, {}, "Parent folder changed. No request sent."); return;
                }
            }
            if (m_lifecycle == "folder-create") { sendFolderWrite(); return; }
            const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model"}}).toJson(QJsonDocument::Compact);
            api("folder/show", true, [this, live](int, bool ok, QJsonDocument doc) {
                const auto o = doc.object();
                const bool trash = m_lifecycle == "folder-restore" || m_lifecycle == "folder-purge";
                if (!ok || !ordinaryFolder(o, trash) || o.value("id").toString() != m_writeId || o.value("revision") != m_writeBody.value("revision") || qGuiApp->applicationState() != Qt::ApplicationActive) {
                    endWrite(false, {}, "Folder changed or unavailable. No request sent. Refresh first."); return;
                }
                // Restore a parent first rather than silently restoring under an unavailable ancestor.
                if (m_lifecycle != "folder-purge" && !validParent(live, m_writeId, o.value("parent").toString())) {
                    endWrite(false, {}, "Parent folder unavailable. Restore the parent or refresh first. No request sent."); return;
                }
                m_beforeWrite = o;
                if (m_lifecycle == "folder-edit") {
                    m_writeBody.insert("favorite", o.value("favorite"));
                    m_writeBody.insert("edited", o.value("edited"));
                    if (o.value("cseKey").isString()) m_writeBody.insert("cseKey", o.value("cseKey"));
                }
                sendFolderWrite();
            }, query);
        });
    }
    void sendFolderWrite() {
        if (qGuiApp->applicationState() != Qt::ApplicationActive || m_writeSent) { endWrite(false, {}, "Folder operation interrupted. No request sent."); return; }
        const bool create = m_lifecycle == "folder-create", edit = m_lifecycle == "folder-edit", purge = m_lifecycle == "folder-purge";
        const QString action = create ? "folder/create" : edit ? "folder/update" : m_lifecycle == "folder-restore" ? "folder/restore" : "folder/delete";
        m_writeSent = true;
        api(action, true, [this, create, edit, purge](int code, bool ok, QJsonDocument doc) {
            const auto response = doc.object();
            const QString id = response.value("id").toString();
            const bool ack = ok && code == (create ? 201 : 200) && !id.isEmpty() && id != rootFolder() && (create || id == m_writeId);
            if (create) {
                if (!ack) { endWrite(false, {}, "Folder creation not confirmed. Refresh and check Nextcloud; do not repeat blindly."); return; }
                m_writeId = id;
            }
            if (purge) {
                if (!ack) { endWrite(false, {}, "Permanent folder deletion not confirmed. Check Nextcloud; do not retry blindly."); return; }
                verifyFolderPurge(false); return;
            }
            const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model"}}).toJson(QJsonDocument::Compact);
            api("folder/show", true, [this, create, edit, ack](int, bool ok, QJsonDocument doc) {
                const auto o = doc.object();
                if (!ok || !ordinaryFolder(o, m_lifecycle == "folder-trash") || o.value("id").toString() != m_writeId) {
                    endWrite(false, {}, "Folder state not verified. Refresh and check Nextcloud."); return;
                }
                if ((create || edit) && (o.value("label") != m_writeBody.value("label") || o.value("parent") != m_writeBody.value("parent") || (edit && o.value("favorite") != m_writeBody.value("favorite")))) {
                    endWrite(false, {}, "Requested folder values not verified. Refresh and check Nextcloud."); return;
                }
                const bool moved = m_lifecycle == "folder-restore" && o.value("parent") != m_beforeWrite.value("parent");
                endWrite(true, m_writeId, moved ? "Folder restored to a different parent; check its location." : ack ? "Folder operation verified." : "Folder state verified, but response not confirmed.", moved || !ack);
            }, query);
        }, QJsonDocument(m_writeBody).toJson(QJsonDocument::Compact));
    }
    void verifyFolderPurge(bool trash) {
        api(trash ? "folder/find" : "folder/list", true, [this, trash](int, bool ok, QJsonDocument doc) {
            QVector<Folder> result;
            if (!ok || !parseFolders(doc, trash, result)) { endWrite(false, {}, "Folder deletion acknowledged but read-back failed. Check Nextcloud."); return; }
            for (const auto &f : result) if (f.id == m_writeId) { endWrite(false, {}, "Folder deletion not verified. Check Nextcloud."); return; }
            if (!trash) verifyFolderPurge(true);
            else endWrite(true, m_writeId, "Folder deletion acknowledged and verified in both visible folder lists.");
        }, trash ? QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model\"}") : QByteArray("{\"details\":\"model\"}"));
    }
    struct Tag { QString id, label, color, revision; bool trashed; QStringList passwordIds; };
    QVector<Tag> m_tags, m_pendingTags, m_trashTags, m_pendingTrashTags;
    static bool validTagColor(const QString &color) {
        return QRegularExpression(QStringLiteral("^#[0-9a-fA-F]{6}$")).match(color).hasMatch() && color.size() == 7;
    }
    static QVariantMap tagMap(const Tag &t) {
        return {{"id", t.id}, {"label", t.label}, {"color", t.color}, {"revision", t.revision}, {"trashed", t.trashed}, {"isTag", true}, {"passwordIds", QVariant(t.passwordIds)}};
    }
    static bool ordinaryTag(const QJsonObject &o, bool trash) {
        return o.value("id").isString() && !o.value("id").toString().isEmpty() &&
            o.value("label").isString() && o.value("color").isString() &&
            o.value("revision").isString() && !o.value("revision").toString().isEmpty() &&
            o.value("hidden") == QJsonValue(false) && o.value("trashed") == QJsonValue(trash) &&
            o.value("cseType").toString() == "none" && o.value("favorite").isBool();
    }
    static bool parseTags(const QJsonDocument &doc, bool trash, QVector<Tag> &out, bool withPasswordIds = false) {
        if (!doc.isArray()) return false;
        for (const auto &value : doc.array()) {
            const auto o = value.toObject();
            if (!ordinaryTag(o, trash)) return false;
            const auto id = o.value("id").toString();
            for (const auto &t : out) if (t.id == id) return false;
            QStringList passwordIds;
            if (withPasswordIds) {
                const auto ids = o.value("passwords");
                if (!ids.isArray()) return false;
                for (const auto &v : ids.toArray()) {
                    if (!v.isString() || v.toString().isEmpty() || passwordIds.contains(v.toString())) return false;
                    passwordIds.append(v.toString());
                }
            }
            out.append(Tag{id, o.value("label").toString(), o.value("color").toString(), o.value("revision").toString(), trash, passwordIds});
        }
        std::stable_sort(out.begin(), out.end(), [](const Tag &a, const Tag &b) {
            return QString::localeAwareCompare(a.label.toCaseFolded(), b.label.toCaseFolded()) < 0;
        });
        return true;
    }
    void startTagWrite() {
        m_writeInProgress = true; m_writeSent = false; m_vaultBusy = true;
        m_vaultMessage = "Checking tag before operation..."; emit vaultChanged();
        QTimer::singleShot(0, this, [this]() {
            if (!m_writeInProgress || m_state != "connected") return;
            if (m_apiSession.isEmpty()) openWriteSession();
            else closeApi([this](bool closed) {
                if (closed) openWriteSession();
                else completeWrite(false, {}, "Previous session close unconfirmed. Refresh first.");
            });
        });
    }
    void checkTagWrite() {
        if (m_lifecycle == "tag-create") { sendTagWrite(); return; }
        const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model"}}).toJson(QJsonDocument::Compact);
        api("tag/show", true, [this](int, bool ok, QJsonDocument doc) {
            const auto o = doc.object();
            const bool trash = m_lifecycle == "tag-restore" || m_lifecycle == "tag-purge";
            if (!ok || !ordinaryTag(o, trash) || o.value("id").toString() != m_writeId || o.value("revision") != m_writeBody.value("revision") || qGuiApp->applicationState() != Qt::ApplicationActive) {
                endWrite(false, {}, "Tag changed or unavailable. No request sent. Refresh first."); return;
            }
            m_beforeWrite = o;
            if (m_lifecycle == "tag-edit") {
                m_writeBody.insert("favorite", o.value("favorite"));
                m_writeBody.insert("edited", o.value("edited"));
                if (o.value("cseKey").isString()) m_writeBody.insert("cseKey", o.value("cseKey"));
            }
            sendTagWrite();
        }, query);
    }
    void sendTagWrite() {
        if (qGuiApp->applicationState() != Qt::ApplicationActive || m_writeSent) { endWrite(false, {}, "Tag operation interrupted. No request sent."); return; }
        const bool create = m_lifecycle == "tag-create", edit = m_lifecycle == "tag-edit", purge = m_lifecycle == "tag-purge";
        const QString action = create ? "tag/create" : edit ? "tag/update" : m_lifecycle == "tag-restore" ? "tag/restore" : "tag/delete";
        m_writeSent = true;
        api(action, true, [this, create, edit, purge](int code, bool ok, QJsonDocument doc) {
            const auto response = doc.object();
            const QString id = response.value("id").toString();
            const bool ack = ok && code == (create ? 201 : 200) && !id.isEmpty() && (create || id == m_writeId);
            if (create) {
                if (!ack) { endWrite(false, {}, "Tag creation not confirmed. Refresh and check Nextcloud; do not repeat blindly."); return; }
                m_writeId = id;
            }
            if (purge) {
                if (!ack) { endWrite(false, {}, "Permanent tag deletion not confirmed. Check Nextcloud; do not retry blindly."); return; }
                verifyTagPurge(false); return;
            }
            const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model"}}).toJson(QJsonDocument::Compact);
            api("tag/show", true, [this, create, edit, ack](int, bool ok, QJsonDocument doc) {
                const auto o = doc.object();
                if (!ok || !ordinaryTag(o, m_lifecycle == "tag-trash") || o.value("id").toString() != m_writeId) {
                    endWrite(false, {}, "Tag state not verified. Refresh and check Nextcloud."); return;
                }
                if ((create || edit) && (o.value("label") != m_writeBody.value("label") || o.value("color").toString().compare(m_writeBody.value("color").toString(), Qt::CaseInsensitive) != 0 || (edit && o.value("favorite") != m_writeBody.value("favorite")))) {
                    endWrite(false, {}, "Requested tag values not verified. Refresh and check Nextcloud."); return;
                }
                endWrite(true, m_writeId, ack ? "Tag operation verified." : "Tag state verified, but response not confirmed.", !ack);
            }, query);
        }, QJsonDocument(m_writeBody).toJson(QJsonDocument::Compact));
    }
    void verifyTagPurge(bool trash) {
        api(trash ? "tag/find" : "tag/list", true, [this, trash](int, bool ok, QJsonDocument doc) {
            QVector<Tag> result;
            if (!ok || !parseTags(doc, trash, result)) { endWrite(false, {}, "Tag deletion acknowledged but read-back failed. Check Nextcloud."); return; }
            for (const auto &t : result) if (t.id == m_writeId) { endWrite(false, {}, "Tag deletion not verified. Check Nextcloud."); return; }
            if (!trash) verifyTagPurge(true);
            else endWrite(true, m_writeId, "Tag deletion acknowledged and verified in both visible tag lists.");
        }, trash ? QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model\"}") : QByteArray("{\"details\":\"model\"}"));
    }
    bool m_descending = false;
    QVector<Record> m_records, m_pendingRecords;
    bool m_vaultBusy = false, m_vaultReady = false;
    bool m_writeInProgress = false, m_writeSent = false;
    QString m_writeId, m_writeWarning, m_lifecycle;
    QJsonObject m_writeBody;
    QStringList m_expectedTags, m_requestedTags, m_preservedTrashTags;
    QJsonObject m_beforeWrite;
    static bool sameTags(QStringList a, QStringList b) { a.sort(); b.sort(); return a == b; }
    void clearWrite() {
        m_writeBody = QJsonObject(); m_beforeWrite = QJsonObject(); m_writeId.clear(); m_expectedTags.clear(); m_requestedTags.clear(); m_preservedTrashTags.clear();
        m_writeInProgress = false; m_writeSent = false; m_lifecycle.clear();
    }
    void completeWrite(bool success, const QString &id, const QString &message, bool report = false) {
        const QString operation = m_lifecycle;
        clearWrite(); m_vaultReady = false; m_vaultBusy = false;
        if (!success || report || message.contains("unconfirmed")) m_writeWarning = message;
        emit vaultChanged();
        if (operation.isEmpty()) emit writeCompleted(success, id, message);
        else emit lifecycleCompleted(success, operation, message);
    }
    void endWrite(bool success, QString id, const QString &message, bool report = false) {
        m_writeBody = QJsonObject(); m_beforeWrite = QJsonObject(); m_requestedTags.clear(); m_preservedTrashTags.clear(); m_expectedTags.clear();
        if (m_apiSession.isEmpty()) { completeWrite(success, id, message, report); return; }
        closeApi([this, success, id, message, report](bool closed) {
            QString msg = message;
            if (!closed) msg += " Session close unconfirmed; refresh before another write.";
            completeWrite(success, id, msg, report);
        });
    }
    static bool ordinaryRecord(const QJsonObject &obj, bool trashed = false) {
        // Fail closed on missing security metadata; shared/hidden/encrypted records are not supported for writes.
        return obj.value("editable") == QJsonValue(true) && obj.value("shared") == QJsonValue(false)
            && obj.contains("share") && obj.value("share").isNull()
            && obj.value("hidden") == QJsonValue(false) && obj.value("trashed") == QJsonValue(trashed)
            && obj.value("cseType").toString() == "none" && obj.value("customFields").isString()
            && obj.value("revision").isString() && !obj.value("revision").toString().isEmpty();
    }
    void openWriteSession() {
        api("session/request", false, [this](int code, bool ok, QJsonDocument doc) {
            if (!ok || !((doc.isObject() && doc.object().isEmpty()) || (doc.isArray() && doc.array().isEmpty()))) {
                endWrite(false, QString(), QString("Write session unavailable (HTTP %1). No write sent.").arg(code)); return;
            }
            api("session/open", true, [this](int code, bool ok, QJsonDocument doc) {
                if (!ok || !doc.isObject() || doc.object().value("success") != QJsonValue(true) || m_apiSession.isEmpty()) {
                    endWrite(false, QString(), QString("Write session open failed (HTTP %1). No write sent.").arg(code)); return;
                }
                if (m_lifecycle.startsWith("folder-")) checkFolderWrite();
                else if (m_lifecycle.startsWith("tag-")) checkTagWrite();
                else if (!m_lifecycle.isEmpty()) checkLifecycle();
                else if (m_writeId.isEmpty()) sendWrite();
                else checkWriteRevision();
            });
        });
    }
    // Only bounded, structured API error identifiers are displayed or logged.
    // Never log a response body, server message, URL, record ID or credentials.
    static QString apiErrorSummary(int code, const QJsonDocument &doc) {
        QString summary = code ? QString("HTTP %1").arg(code) : QStringLiteral("network error");
        const auto obj = doc.object();
        if (obj.value("status").toString() != "error") return summary;
        const auto value = obj.value("id");
        QString errorId;
        if (value.isString()) {
            const QString candidate = value.toString();
            if (QRegularExpression(QStringLiteral("\\A[0-9a-fA-F]{8}\\z")).match(candidate).hasMatch()) errorId = candidate;
        } else if (value.isDouble() && value.toDouble() >= 0 && value.toDouble() <= 4294967295.0 && value.toDouble() == double(qint64(value.toDouble()))) {
            errorId = QString::number(qint64(value.toDouble()));
        }
        if (!errorId.isEmpty()) summary += " / API " + errorId;
        return summary;
    }
    static bool readTagIds(const QJsonObject &obj, QStringList &ids) {
        ids.clear();
        if (!obj.value("tags").isArray()) return false;
        for (const auto &v : obj.value("tags").toArray()) {
            const auto tag = v.toObject(); const QString id = tag.value("id").toString();
            if (!v.isObject() || id.isEmpty() || ids.contains(id)) return false;
            ids.append(id);
        }
        return true;
    }
    static QStringList verifiedFields() {
        return {"label", "username", "password", "url", "notes", "favorite", "folder", "customFields", "hidden", "cseType"};
    }
    static bool validWriteFields(const QJsonObject &obj) {
        for (const auto &key : verifiedFields()) {
            const auto value = obj.value(key);
            if (key == "favorite" || key == "hidden") { if (!value.isBool()) return false; }
            else if (!value.isString()) return false;
        }
        return true;
    }
    void checkLifecycle() {
        const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model"}}).toJson(QJsonDocument::Compact);
        api("password/show", true, [this](int, bool ok, QJsonDocument doc) {
            const auto obj = doc.object();
            if (!ok || !ordinaryRecord(obj, m_lifecycle != "trash") || !obj.value("folder").isString() || obj.value("id").toString() != m_writeId ||
                obj.value("revision") != m_writeBody.value("revision") || qGuiApp->applicationState() != Qt::ApplicationActive) {
                endWrite(false, {}, "Record changed or unavailable. No request sent. Refresh first."); return;
            }
            m_beforeWrite.insert("folder", obj.value("folder"));
            const auto body = QJsonDocument(m_writeBody).toJson(QJsonDocument::Compact);
            m_writeSent = true;
            api(m_lifecycle == "restore" ? "password/restore" : "password/delete", true,
                [this](int code, bool ok, QJsonDocument doc) {
                    const bool ack = ok && code == 200 && doc.object().value("id").toString() == m_writeId;
                    if (m_lifecycle == "purge") {
                        if (!ack) { endWrite(false, {}, "Permanent deletion not confirmed (" + apiErrorSummary(code, doc) + "). Check Nextcloud; do not retry blindly."); return; }
                        verifyPurge(false); return;
                    }
                    const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model"}}).toJson(QJsonDocument::Compact);
                    api("password/show", true, [this, ack](int, bool ok, QJsonDocument doc) {
                        const auto obj = doc.object();
                        if (!ok || obj.value("id").toString() != m_writeId || obj.value("trashed") != QJsonValue(m_lifecycle == "trash") || !obj.value("folder").isString()) {
                            endWrite(false, {}, "Requested record state could not be verified. Refresh and check Nextcloud."); return;
                        }
                        const QString msg = m_lifecycle == "trash" ? "Password moved to trash." : "Password restored.";
                        const bool movedFolder = m_lifecycle == "restore" && obj.value("folder") != m_beforeWrite.value("folder");
                        const QString location = movedFolder ? QStringLiteral(" Restored to a different folder; check its location.") : QString();
                        endWrite(true, m_writeId, msg + location + (ack ? QString() : QStringLiteral(" Server response was not confirmed; state verified.")), !ack || movedFolder);
                    }, query);
                }, body);
        }, query);
    }
    void verifyPurge(bool trash) {
        const QByteArray body = trash ? QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model\"}") : QByteArray("{\"details\":\"model\"}");
        api(trash ? "password/find" : "password/list", true, [this, trash](int, bool ok, QJsonDocument doc) {
            if (!ok || !doc.isArray()) { endWrite(false, {}, "Permanent deletion acknowledged, but read-back failed. Refresh and check Nextcloud."); return; }
            for (const auto &v : doc.array()) {
                const auto o = v.toObject();
                if (!v.isObject() || !o.value("id").isString() || o.value("id").toString().isEmpty() || o.value("id").toString() == m_writeId) {
                    endWrite(false, {}, "Permanent deletion could not be verified. Refresh and check Nextcloud."); return;
                }
            }
            if (!trash) verifyPurge(true);
            else endWrite(true, m_writeId, "Password permanently deleted from the vault.");
        }, body);
    }
    void checkWriteRevision() {
        const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model+tags"}}).toJson(QJsonDocument::Compact);
        api("password/show", true, [this](int, bool ok, QJsonDocument doc) {
            const auto obj = doc.object();
            QStringList currentTags;
            if (!ok || !doc.isObject() || !ordinaryRecord(obj) || obj.value("id").toString() != m_writeId ||
                obj.value("revision") != m_writeBody.value("revision") || !readTagIds(obj, currentTags) || !sameTags(currentTags, m_expectedTags) || !validWriteFields(obj)) {
                endWrite(false, QString(), "Record changed, is unavailable or cannot be edited. No write sent. Cancel and refresh."); return;
            }
            // Retain only comparison fields in RAM until verification, never on disk.
            for (const auto &key : verifiedFields()) m_beforeWrite.insert(key, obj.value(key));
            if (m_writeBody.contains("tags")) checkDeletedTagRelations();
            else sendWrite();
        }, query);
    }
    // Reverse lookup is necessary because password/show filters trashed tags.
    void checkDeletedTagRelations() {
        api("tag/find", true, [this](int, bool ok, QJsonDocument doc) {
            QVector<Tag> tags;
            if (!ok || !parseTags(doc, true, tags, true)) {
                endWrite(false, {}, "Deleted tag associations unavailable. No write sent. Refresh first."); return;
            }
            QStringList merged;
            if (!FnpTags::preserveDeleted(m_requestedTags, m_expectedTags, tags, m_writeId, merged, m_preservedTrashTags)) {
                endWrite(false, {}, "Tag state changed. No write sent. Cancel and refresh."); return;
            }
            QJsonArray payload;
            for (const auto &id : merged) payload.append(id.isEmpty() ? QStringLiteral("") : id);
            m_writeBody.insert("tags", payload);
            if (qGuiApp->applicationState() != Qt::ApplicationActive) { endWrite(false, {}, "Password operation interrupted. No write sent."); return; }
            sendWrite();
        }, QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model+password-ids\"}"));
    }
    void verifyDeletedTagRelations(const QString &diagnostic, bool confirmed) {
        api("tag/find", true, [this, diagnostic, confirmed](int, bool ok, QJsonDocument doc) {
            QVector<Tag> tags;
            if (!ok || !parseTags(doc, true, tags, true)) {
                endWrite(false, {}, "Save result could not be verified: deleted tag associations unavailable. Refresh and check Nextcloud before retrying."); return;
            }
            QStringList actual;
            for (const auto &tag : tags) if (tag.passwordIds.contains(m_writeId)) actual.append(tag.id);
            if (!sameTags(actual, m_preservedTrashTags)) {
                endWrite(false, {}, "Deleted tag associations changed during save. Refresh and review Nextcloud; do not retry blindly."); return;
            }
            endWrite(true, m_writeId, confirmed ? QStringLiteral("Password saved.") : "Requested values verified on server (" + diagnostic + ").", !confirmed);
        }, QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model+password-ids\"}"));
    }
    void verifyUnconfirmedUpdate(const QString &diagnostic, bool confirmed = false) {
        m_vaultMessage = "Checking saved password..."; emit vaultChanged();
        const auto query = QJsonDocument(QJsonObject{{"id", m_writeId}, {"details", "model+tags"}}).toJson(QJsonDocument::Compact);
        api("password/show", true, [this, diagnostic, confirmed](int code, bool ok, QJsonDocument doc) {
            const auto obj = doc.object(); QStringList currentTags;
            if (!ok || !doc.isObject() || !ordinaryRecord(obj) || obj.value("id").toString() != m_writeId ||
                !readTagIds(obj, currentTags) || !validWriteFields(obj)) {
                endWrite(false, QString(), "Save result could not be verified (" + diagnostic + "; check " + apiErrorSummary(code, doc) + "). Refresh and check Nextcloud before retrying."); return;
            }
            FnpWrite::Verification verification;
            verification.add(sameTags(currentTags, m_requestedTags), sameTags(currentTags, m_expectedTags), !sameTags(m_expectedTags, m_requestedTags));
            for (const auto &key : verifiedFields()) {
                const auto actual = obj.value(key), desired = m_writeBody.value(key), before = m_beforeWrite.value(key);
                verification.add(actual == desired, actual == before, desired != before);
            }
            if (verification.result() == FnpWrite::Result::Requested) {
                // The desired state is present; this does not prove which client committed it.
                if (m_writeBody.contains("tags")) verifyDeletedTagRelations(diagnostic, confirmed);
                else if (confirmed)
                    endWrite(true, m_writeId, "Password saved.");
                else endWrite(true, m_writeId, "Requested values verified on server (" + diagnostic + ").", true);
                return;
            }
            if (verification.result() == FnpWrite::Result::Unchanged) {
                endWrite(false, QString(), "Requested changes not present; server values unchanged (" + diagnostic + "). Refresh before retrying.");
            } else if (verification.result() == FnpWrite::Result::Partial) {
                endWrite(false, QString(), "Only part of the requested state was verified (" + diagnostic + "). Refresh and review server values; do not retry blindly.");
            } else {
                endWrite(false, QString(), "Server values differ from both original and requested state (" + diagnostic + "). Refresh and review before retrying.");
            }
        }, query);
    }
    void sendWrite() {
        if (qGuiApp->applicationState() != Qt::ApplicationActive || m_writeSent) { endWrite(false, {}, "Password operation interrupted. No write sent."); return; }
        const bool update = !m_writeId.isEmpty();
        const QByteArray body = QJsonDocument(m_writeBody).toJson(QJsonDocument::Compact);
        // For an update, preserve intended values only until the response/readback.
        if (!update) m_writeBody = QJsonObject();
        m_writeSent = true;
        api(update ? "password/update" : "password/create", true, [this, update](int code, bool ok, QJsonDocument doc) {
            const auto obj = doc.object(); const QString id = obj.value("id").toString();
            if (ok && code == (update ? 200 : 201) && doc.isObject() && !id.isEmpty() &&
                    !obj.value("revision").toString().isEmpty() && (!update || id == m_writeId)) {
                // Verify all changed tag assignments, including hidden ones.
                if (update && m_writeBody.contains("tags"))
                    verifyUnconfirmedUpdate(QStringLiteral("HTTP 200"), true);
                else endWrite(true, id, "Password saved.");
            } else {
                const QString diagnostic = apiErrorSummary(code, doc);
                qWarning().noquote() << "Passwords write not confirmed:" << diagnostic;
                // Ambiguous result: read-only verification, no repeat write. Unknown create ID cannot be verified safely.
                if (update) verifyUnconfirmedUpdate(diagnostic);
                else endWrite(false, QString(), "Save not confirmed (" + diagnostic + "). Check Nextcloud and refresh before retrying.");
            }
        }, body);
    }
    QString m_vaultMessage;
    QByteArray m_apiSession;
    QString m_copied;
    quint64 m_copyGeneration = 0;
    void clearCopied() {
        ++m_copyGeneration;
        if (!m_copied.isEmpty() && QGuiApplication::clipboard()->text() == m_copied)
            QGuiApplication::clipboard()->clear();
        m_copied.fill(QChar(0));
        m_copied.clear();
    }
    void copyValue(const QString &value) {
        if (value.isEmpty()) return;
        if (m_copied != value) {
            m_copied.fill(QChar(0));
            m_copied = value;
        }
        QGuiApplication::clipboard()->setText(value);
        const auto generation = ++m_copyGeneration;
        QTimer::singleShot(30000, this, [this, generation]() {
            if (generation == m_copyGeneration) clearCopied();
        });
        // No copied data is passed to the audio/UI layer.
        if (m_soundEnabled && QGuiApplication::clipboard()->text() == value)
            emit copySoundRequested();
    }
    static void wipeRecords(QVector<Record> &rows) {
        for (auto &r : rows) { r.password.fill(QChar(0)); r.password.clear(); r.customFields.fill(QChar(0)); r.customFields.clear(); r.notes.fill(QChar(0)); r.notes.clear(); }
        rows.clear();
    }
    void clearRecords() {
        m_vaultReady = false;
        wipeRecords(m_records); wipeRecords(m_pendingRecords); m_folders.clear(); m_trashFolders.clear(); m_tags.clear(); m_trashTags.clear(); m_pendingFolders.clear(); m_pendingTrashFolders.clear(); m_pendingTags.clear(); m_pendingTrashTags.clear(); emit vaultChanged();
    }
    void finishVault(const QString &message, bool success = false) { m_vaultBusy = false; m_vaultMessage = message; emit vaultChanged(); emit vaultLoadCompleted(success); }
    using ApiResponse = std::function<void(int, bool, QJsonDocument)>;
    void api(const QString &action, bool post, ApiResponse callback, const QByteArray &body = QByteArray("{}")) {
        const QUrl url = endpoint("/index.php/apps/passwords/api/1.0/" + action);
        if (m_user.isEmpty() || m_user.contains(':') || m_token.isEmpty() || !sameOrigin(m_base, url)) {
            callback(0, false, QJsonDocument()); return;
        }
        QNetworkRequest request(url);
        request.setAttribute(QNetworkRequest::FollowRedirectsAttribute, false);
        request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
        request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
        request.setAttribute(QNetworkRequest::CacheSaveControlAttribute, false);
        request.setRawHeader("Accept", "application/json");
        request.setRawHeader("User-Agent", "FelisNextPassw/1.0.0-1");
        request.setRawHeader("Authorization", "Basic " + (m_user + ":" + m_token).toUtf8().toBase64());
        if (!m_apiSession.isEmpty()) request.setRawHeader("X-API-SESSION", m_apiSession);
        QNetworkReply *reply;
        if (post) {
            request.setHeader(QNetworkRequest::ContentTypeHeader, "application/json");
            if (action == "password/update" || action == "password/restore" || action == "password/delete" || action == "folder/update" || action == "folder/restore" || action == "folder/delete" || action == "tag/update" || action == "tag/restore" || action == "tag/delete") {
                // Qt 5.6 supports the QIODevice overload, not the QByteArray overload.
                auto *data = new QBuffer;
                data->setData(body); data->open(QIODevice::ReadOnly);
                reply = m_network.sendCustomRequest(request, (action == "password/delete" || action == "folder/delete" || action == "tag/delete") ? "DELETE" : "PATCH", data);
                data->setParent(reply);
            } else reply = m_network.post(request, body);
        } else reply = m_network.get(request);
        m_apiReply = reply;
        const quint64 generation = m_apiGeneration;
        QTimer::singleShot(20000, reply, [reply]() { if (!reply->isFinished()) reply->abort(); });
        FnpNetwork::readBoundedReply(reply, this, FnpNetwork::VaultResponseLimit,
            [this, reply, callback, generation, action](bool oversized, const QByteArray &body) {
            if (m_apiReply == reply) m_apiReply.clear();
            if (generation != m_apiGeneration) { reply->deleteLater(); return; }
            const int code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
            const bool statusOk = code == 200 || ((action == "password/create" || action == "folder/create" || action == "tag/create") && code == 201);
            const bool httpOk = reply->error() == QNetworkReply::NoError && statusOk;
            const auto session = reply->rawHeader("X-API-SESSION");
            // Retain a session from a size-aborted successful response only so
            // existing failure handling can attempt to close it.
            if ((httpOk || (oversized && statusOk && reply->error() == QNetworkReply::OperationCanceledError)) && !session.isEmpty()) m_apiSession = session;
            if (oversized) {
                qWarning() << "Passwords API response size limit exceeded";
                reply->deleteLater(); callback(0, false, QJsonDocument()); return;
            }
            QJsonParseError err;
            const auto doc = QJsonDocument::fromJson(body, &err);
            reply->deleteLater();
            callback(code, httpOk && err.error == QJsonParseError::NoError, doc);
        });
    }
    void closeApi(std::function<void(bool)> callback) {
        api("session/close", false, [this, callback](int, bool ok, QJsonDocument doc) {
            const bool closed = ok && doc.isObject() && doc.object().value("success") == QJsonValue(true);
            if (closed) m_apiSession.clear();
            callback(closed);
        });
    }
    void failVault(const QString &message) {
        wipeRecords(m_pendingRecords); m_pendingFolders.clear(); m_pendingTrashFolders.clear(); m_pendingTags.clear(); m_pendingTrashTags.clear();
        if (m_apiSession.isEmpty()) { finishVault(message); return; }
        closeApi([this, message](bool closed) {
            finishVault(closed ? message : message + " Session close unconfirmed; retry refresh.");
        });
    }
    void requestApi() {
        api("session/request", false, [this](int code, bool ok, QJsonDocument doc) {
            if (!ok) { failVault(QString("Session request failed (HTTP %1).").arg(code)); return; }
            if (!(doc.isObject() && doc.object().isEmpty()) && !(doc.isArray() && doc.array().isEmpty())) {
                failVault("Additional Passwords authentication is required; not supported in this build."); return;
            }
            api("session/open", true, [this](int code, bool ok, QJsonDocument doc) {
                if (!ok || !doc.isObject() || doc.object().value("success") != QJsonValue(true) || m_apiSession.isEmpty()) {
                    failVault(QString("Session open not confirmed (HTTP %1).").arg(code)); return;
                }
                m_vaultMessage = "Loading folders..."; emit vaultChanged();
                listFoldersApi();
            });
        });
    }
    void listFoldersApi(bool trash = false) {
        api(trash ? "folder/find" : "folder/list", true, [this, trash](int code, bool ok, QJsonDocument doc) {
            auto &target = trash ? m_pendingTrashFolders : m_pendingFolders;
            if (!ok || !parseFolders(doc, trash, target)) { failVault(QString("Folder list failed or metadata invalid (HTTP %1). Retry refresh.").arg(code)); return; }
            std::stable_sort(target.begin(), target.end(), [](const Folder &a, const Folder &b) {
                return QString::localeAwareCompare(a.label.toCaseFolded(), b.label.toCaseFolded()) < 0;
            });
            if (!trash) { listFoldersApi(true); return; }
            for (const auto &f : m_pendingTrashFolders) for (const auto &active : m_pendingFolders) if (f.id == active.id) { failVault("Duplicate folder ID; list not displayed."); return; }
            m_vaultMessage = "Loading tags..."; emit vaultChanged();
            listTagsApi();
        }, trash ? QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model\"}") : QByteArray("{\"details\":\"model\"}"));
    }
    void listTagsApi(bool trash = false) {
        api(trash ? "tag/find" : "tag/list", true, [this, trash](int code, bool ok, QJsonDocument doc) {
            auto &target = trash ? m_pendingTrashTags : m_pendingTags;
            if (!ok || !parseTags(doc, trash, target, trash)) { failVault(QString("Tag list unavailable or unsupported (HTTP %1). Retry refresh.").arg(code)); return; }
            if (!trash) { listTagsApi(true); return; }
            for (const auto &t : m_pendingTrashTags) for (const auto &active : m_pendingTags)
                if (t.id == active.id) { failVault("Duplicate tag ID; list not displayed."); return; }
            m_vaultMessage = "Loading passwords..."; emit vaultChanged();
            listApi();
        }, trash ? QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model+password-ids\"}") : QByteArray("{\"details\":\"model\"}"));
    }
    void listApi(bool trash = false) {
        api(trash ? "password/find" : "password/list", true, [this, trash](int code, bool ok, QJsonDocument doc) {
            if (!ok || !doc.isArray()) { failVault(QString("Password list failed (HTTP %1).").arg(code)); return; }
            for (const auto &value : doc.array()) {
                const auto obj = value.toObject();
                // Reject duplicate IDs across both ordinary lists.
                for (const auto &r : m_pendingRecords) if (r.id == obj.value("id").toString()) { failVault("Duplicate record ID; list not displayed."); return; }
                if (!appendRecord(value, trash)) { failVault("Unexpected or encrypted record; list not displayed."); return; }
            }
            if (!trash) { m_vaultMessage = "Loading trash..."; emit vaultChanged(); listApi(true); return; }
            m_vaultMessage = "Loading trash folder contents..."; emit vaultChanged();
            listTrashContents(0);
        }, trash ? QByteArray("{\"criteria\":{\"trashed\":true},\"details\":\"model+tags\"}") : QByteArray("{\"details\":\"model+tags\"}"));
    }
    bool appendRecord(const QJsonValue &value, bool trash, bool inherited = false) {
        const auto obj = value.toObject();
        if (!value.isObject() || !obj.value("label").isString() || !obj.value("password").isString() ||
            obj.value("cseType").toString("none") != "none") {
            return false;
        }
        if (!obj.value("id").isString() || obj.value("id").toString().isEmpty() || obj.value("trashed") != QJsonValue(trash)) {
            return false;
        }
        if (!obj.value("tags").isArray()) {
            return false;
        }
        QStringList tags, tagIds;
        for (const auto &tagValue : obj.value("tags").toArray()) {
            const auto tag = tagValue.toObject();
            if (!tagValue.isObject() || !tag.value("label").isString() || tag.value("id").toString().isEmpty() || tag.value("cseType").toString("none") != "none") {
                return false;
            }
            tags.append(tag.value("label").toString());
            tagIds.append(tag.value("id").toString());
        }
        tags.sort(Qt::CaseInsensitive);
        m_pendingRecords.append(Record{obj.value("id").toString(), obj.value("label").toString(), obj.value("username").toString(), obj.value("url").toString(), obj.value("password").toString(), obj.value("notes").toString(), obj.value("favorite").toBool(), tags, obj.value("folder").toString(), tagIds, obj.value("revision").toString(), obj.value("customFields").toString(), qint64(obj.value("edited").toDouble()), !inherited && ordinaryRecord(obj, trash), trash, inherited});
        return true;
    }
    // folder/find deliberately excludes suspended descendants. Read the actual tree
    // through folder/show, without unsuspending or changing any server object.
    void listTrashContents(int index) {
        if (index >= m_pendingTrashFolders.size()) {
            // Every descendant has been validated against its parent. Detect inconsistent
            // snapshots before publishing any secrets to the UI.
            for (const auto &f : m_pendingTrashFolders) {
                QString parent = f.parentId; QStringList seen; seen.append(f.id);
                while (parent != rootFolder()) {
                    if (seen.contains(parent)) { failVault("Cycle in trash hierarchy. Retry refresh."); return; }
                    seen.append(parent);
                    bool found = false;
                    for (const auto &p : m_pendingTrashFolders) if (p.id == parent) { parent = p.parentId; found = true; break; }
                    if (!found) break;
                }
            }
            for (const auto &r : m_pendingRecords) if (!r.trashed && !r.inheritedTrash)
                for (const auto &f : m_pendingTrashFolders) if (r.folderId == f.id) { failVault("Folder state changed during refresh. Retry refresh."); return; }
            for (const auto &f : m_pendingFolders)
                for (const auto &t : m_pendingTrashFolders) if (f.parentId == t.id) { failVault("Folder state changed during refresh. Retry refresh."); return; }
            std::stable_sort(m_pendingTrashFolders.begin(), m_pendingTrashFolders.end(), [](const Folder &a, const Folder &b) {
                return QString::localeAwareCompare(a.label.toCaseFolded(), b.label.toCaseFolded()) < 0;
            });
            finishLists(); return;
        }
        const Folder expected = m_pendingTrashFolders.at(index);
        const QJsonObject body{{"id", expected.id}, {"details", "model+folders+passwords+password-tags"}};
        api("folder/show", true, [this, index, expected](int, bool ok, QJsonDocument doc) {
            const auto o = doc.object();
            if (!ok || !ordinaryFolder(o, expected.trashed) || o.value("id").toString() != expected.id ||
                o.value("revision").toString() != expected.revision || o.value("parent").toString() != expected.parentId ||
                !o.value("folders").isArray() || !o.value("passwords").isArray()) {
                failVault("Trash folder contents unavailable or changed. Retry refresh."); return;
            }
            for (const auto &value : o.value("folders").toArray()) {
                const auto child = value.toObject(); const auto id = child.value("id").toString();
                if (!ordinaryFolder(child, false) || child.value("parent").toString() != expected.id) { failVault("Invalid trash subfolder. Retry refresh."); return; }
                for (const auto &f : m_pendingFolders) if (f.id == id) { failVault("Folder state changed during refresh. Retry refresh."); return; }
                for (const auto &f : m_pendingTrashFolders) if (f.id == id) { failVault("Duplicate or cyclic trash folder. Retry refresh."); return; }
                m_pendingTrashFolders.append(Folder{id, child.value("label").toString(), expected.id, child.value("revision").toString(), false, true});
            }
            for (const auto &value : o.value("passwords").toArray()) {
                const auto child = value.toObject(); const auto id = child.value("id").toString();
                if (!child.value("trashed").isBool() || child.value("hidden") != QJsonValue(false) || child.value("folder").toString() != expected.id || id.isEmpty()) { failVault("Invalid password in trash folder. Retry refresh."); return; }
                const bool trashed = child.value("trashed").toBool();
                bool known = false;
                for (const auto &r : m_pendingRecords) if (r.id == id) {
                    // A separately deleted password can already be present in password/find.
                    if (!trashed || !r.trashed || r.folderId != expected.id || r.revision != child.value("revision").toString()) { failVault("Password state changed during refresh. Retry refresh."); return; }
                    known = true; break;
                }
                if (!known && !appendRecord(value, trashed, !trashed)) { failVault("Invalid or encrypted password in trash folder."); return; }
            }
            listTrashContents(index + 1);
        }, QJsonDocument(body).toJson(QJsonDocument::Compact));
    }
    void finishLists() {
        std::stable_sort(m_pendingRecords.begin(), m_pendingRecords.end(), [](const Record &a, const Record &b) {
            return QString::localeAwareCompare(a.label.toCaseFolded(), b.label.toCaseFolded()) < 0;
        });
        m_vaultMessage = "Closing Passwords session..."; emit vaultChanged();
        closeApi([this](bool closed) {
            if (!closed) { wipeRecords(m_pendingRecords); m_pendingFolders.clear(); m_pendingTrashFolders.clear(); m_pendingTags.clear(); m_pendingTrashTags.clear(); finishVault("Session close unconfirmed; list discarded. Retry refresh."); return; }
            m_records.swap(m_pendingRecords); m_pendingRecords.clear();
            m_folders.swap(m_pendingFolders); m_pendingFolders.clear();
            m_trashFolders.swap(m_pendingTrashFolders); m_pendingTrashFolders.clear();
            m_tags.swap(m_pendingTags); m_pendingTags.clear();
            m_trashTags.swap(m_pendingTrashTags); m_pendingTrashTags.clear();
            m_vaultReady = true;
            finishVault(QString("%1 record(s) loaded. Session closed.").arg(m_records.size()), true);
        });
    }
    bool m_usingLegacy = false;
    int m_lockSeconds = 30;
    bool m_soundEnabled = false;
    qint64 m_backgroundSince = 0, m_retryUntil = 0;
    QTimer m_backgroundTimer, m_pinTimer;
    bool m_displaySubscribed = false, m_tkSubscribed = false, m_displayKnown = false, m_tkKnown = false;
    bool m_screenOff = false, m_tkLocked = false;
    quint64 m_displayGeneration = 0, m_tkGeneration = 0, m_apiGeneration = 0;
    QPointer<QNetworkReply> m_apiReply;
    FnpPin::Pepper m_pepper{};
    FnpPin::Bytes m_envelope;
    int m_failedPins = 0;
    bool m_pinWaiting = false;
    SecretManager m_manager;
    QNetworkAccessManager m_network;
    QElapsedTimer m_deadline;
    QUrl m_base, m_poll;
    QString m_user, m_token, m_pollToken;
    QString m_state = "initial", m_message = "Starting...";
    bool m_stored = false, m_storeAttempted = false;
    bool m_warnIfNoSecret = false;
};
int main(int argc, char **argv) {
    QScopedPointer<QGuiApplication> app(SailfishApp::application(argc, argv));
    app->setApplicationVersion(QStringLiteral("1.0.0-1"));
    UiTranslator translator;
    uiTranslator = &translator;
    if (!translator.isEmpty()) app->installTranslator(&translator);
    Controller controller;
    QScopedPointer<QQuickView> view(SailfishApp::createView());
    view->rootContext()->setContextProperty(QStringLiteral("controller"), &controller);
    view->rootContext()->setContextProperty(QStringLiteral("buildVersion"), app->applicationVersion());
    view->setSource(QUrl(QStringLiteral("qrc:/main.qml")));
    if (view->status() == QQuickView::Error) return 1;
    view->show();
    return app->exec();
}
#include "main.moc"
