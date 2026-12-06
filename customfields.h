#ifndef FNP_CUSTOMFIELDS_H
#define FNP_CUSTOMFIELDS_H

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QVariantList>
#include <QVariantMap>

namespace FnpFields {
inline QJsonArray parse(const QString &raw) {
    QJsonParseError error;
    const auto doc = QJsonDocument::fromJson(raw.toUtf8(), &error);
    return error.error == QJsonParseError::NoError && doc.isArray() ? doc.array() : QJsonArray();
}
inline bool visibleField(const QJsonObject &field) {
    if (!field.value("label").isString() || !field.value("type").isString() || !field.value("value").isString()) return false;
    const auto label = field.value("label").toString();
    const auto type = field.value("type").toString();
    if (label.startsWith('_')) return false;
    // Fail closed on internal or unknown types; preserve the raw JSON for writes.
    return type == "text" || type == "secret" || type == "email" || type == "url" || type == "file";
}
inline QJsonObject fieldAt(const QString &raw, int index) {
    const auto array = parse(raw);
    if (index < 0 || index >= array.size() || !array.at(index).isObject()) return {};
    const auto field = array.at(index).toObject();
    return visibleField(field) ? field : QJsonObject();
}
inline QVariantList displayFields(const QString &raw) {
    QVariantList result;
    const auto array = parse(raw);
    for (int i = 0; i < array.size(); ++i) {
        if (!array.at(i).isObject()) continue;
        const auto field = array.at(i).toObject();
        if (!visibleField(field)) continue;
        const auto type = field.value("type").toString();
        const auto value = field.value("value").toString();
        const bool secret = type == "secret";
        result.append(QVariantMap{{"fieldIndex", i}, {"label", field.value("label").toString()},
                                  {"type", type}, {"secret", secret}, {"hasValue", !value.isEmpty()},
                                  {"value", secret ? QString() : value}});
    }
    return result;
}
}
#endif
