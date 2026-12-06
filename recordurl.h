#pragma once
#include <QString>
#include <QUrl>

namespace FnpWrite {
// Record URLs are optional. Never resolve DNS, fetch a URL or rewrite user input.
// Match the set of schemes the detail page can open, including local hosts/IPs.
inline bool validRecordUrl(const QString &value) {
    if (value.isEmpty()) return true;
    if (value.size() > 2048) return false;
    for (const QChar ch : value) {
        if (ch.isSpace() || ch.category() == QChar::Other_Control || ch == QLatin1Char('\\')) return false;
    }
    const QUrl url(value, QUrl::StrictMode);
    return url.isValid() && !url.host().isEmpty() &&
           (url.scheme() == QStringLiteral("http") || url.scheme() == QStringLiteral("https")) &&
           url.userInfo().isEmpty() && !url.authority().contains(QLatin1Char('@')) && url.port() != 0;
}
}
