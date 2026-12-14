// Uses the same policy and bounded reader as the app, but only dummy data.
#include "../security/networkpolicy.h"
#include "../security/boundedreply.h"
#include <QCoreApplication>
#include <QNetworkAccessManager>
#include <QEventLoop>
#include <QSslConfiguration>
#include <QSslSocket>
#include <QSslCertificate>
#include <QDebug>

struct Result {
    int code = 0;
    QNetworkReply::NetworkError error = QNetworkReply::UnknownNetworkError;
    bool oversized = false;
    bool completed = false;
    QByteArray body;
};

static Result request(const QUrl &url, const QList<QSslCertificate> &ca, qint64 limit = FnpNetwork::LoginResponseLimit) {
    QNetworkAccessManager network;
    QNetworkRequest req(url);
    FnpNetwork::configureRequest(req);
    req.setRawHeader("Authorization", "Basic Zml4dHVyZTpkdW1teQ==");
    if (!ca.isEmpty()) {
        QSslConfiguration ssl = req.sslConfiguration();
        ssl.setCaCertificates(ca);
        req.setSslConfiguration(ssl);
    }
    QEventLoop loop;
    Result result;
    QNetworkReply *reply = network.get(req);
    FnpNetwork::readBoundedReply(reply, &loop, limit, [&](bool oversized, const QByteArray &body) {
        result.code = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
        result.error = reply->error();
        result.oversized = oversized;
        result.body = body;
        result.completed = true;
        loop.quit();
    });
    QTimer::singleShot(10000, reply, [reply]() { if (!reply->isFinished()) reply->abort(); });
    if (!result.completed) loop.exec();
    return result;
}

#define CHECK(expr) do { if (!(expr)) { qCritical() << "FAIL" << #expr << __LINE__; return 1; } } while (false)

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    const QStringList args = app.arguments();
    CHECK(args.size() == 4);
    CHECK(QSslSocket::supportsSsl());
    const QUrl origin(args[1]);
    const QUrl wrongHost(args[2]);
    const auto ca = QSslCertificate::fromPath(args[3]);
    CHECK(!ca.isEmpty());
    using FnpNetwork::sameOrigin;
    using FnpNetwork::validHttps;
    CHECK(sameOrigin(QUrl("https://example.test"), QUrl("https://EXAMPLE.test:443/a")));
    CHECK(!sameOrigin(QUrl("https://example.test"), QUrl("https://other.test")));
    CHECK(!sameOrigin(QUrl("https://example.test"), QUrl("https://example.test:444")));
    CHECK(!sameOrigin(QUrl("https://example.test"), QUrl("http://example.test")));
    CHECK(!validHttps(QUrl("https://user@example.test")));
    CHECK(!validHttps(QUrl("https://example.test/#fragment")));
    CHECK(!validHttps(QUrl("file:///tmp/test")));
    const Result baseline = request(origin.resolved(QUrl("/ok")), ca);
    CHECK(baseline.completed && baseline.error == QNetworkReply::NoError && baseline.code == 200 && baseline.body == "{}");
    const Result untrusted = request(origin.resolved(QUrl("/untrusted")), {});
    CHECK(untrusted.completed && untrusted.error == QNetworkReply::SslHandshakeFailedError && untrusted.code == 0);
    const Result mismatch = request(wrongHost.resolved(QUrl("/wrong-host")), ca);
    CHECK(mismatch.completed && mismatch.error == QNetworkReply::SslHandshakeFailedError && mismatch.code == 0);
    for (const int code : {301, 302, 307, 308}) {
        for (const QString &target : {QStringLiteral("http"), QStringLiteral("cross"), QStringLiteral("same")}) {
            const QString path = QString("/redirect/%1/%2").arg(code).arg(target);
            const Result redirected = request(origin.resolved(QUrl(path)), ca);
            CHECK(redirected.completed && redirected.code == code);
        }
    }
    const Result exact = request(origin.resolved(QUrl("/chunked-exact")), ca, 65536);
    CHECK(exact.completed && exact.error == QNetworkReply::NoError && !exact.oversized && exact.body.size() == 65536);
    const Result over = request(origin.resolved(QUrl("/chunked-over")), ca, 65536);
    CHECK(over.completed && over.oversized && over.body.isEmpty());
    qInfo("PASS: native HTTPS policy and chunked response fixture");
    return 0;
}
