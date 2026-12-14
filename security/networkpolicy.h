#pragma once
#include <QNetworkRequest>
#include <QUrl>

namespace FnpNetwork {
inline bool validHttps(const QUrl &url) {
    return url.isValid() && url.scheme().compare("https", Qt::CaseInsensitive) == 0 && !url.host().isEmpty()
        && url.userInfo().isEmpty() && !url.authority().contains('@') && !url.hasFragment();
}
inline bool sameOrigin(const QUrl &a, const QUrl &b) {
    return validHttps(a) && validHttps(b) && a.host().compare(b.host(), Qt::CaseInsensitive) == 0
        && a.port(443) == b.port(443);
}
inline void configureRequest(QNetworkRequest &request) {
    request.setAttribute(QNetworkRequest::FollowRedirectsAttribute, false);
    request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
    request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
    request.setAttribute(QNetworkRequest::CacheSaveControlAttribute, false);
    // Keep Qt's default TLS certificate and peer verification. No SSL-error override.
}
}
