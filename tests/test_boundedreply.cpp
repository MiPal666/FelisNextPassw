// Synthetic reply fixture: no Nextcloud, credentials or Secrets required.
#include "../security/boundedreply.h"
#include <QCoreApplication>
#include <QEventLoop>
#include <QDebug>
#include <cstring>

class FakeReply : public QNetworkReply {
public:
    FakeReply() { setOpenMode(QIODevice::ReadOnly | QIODevice::Unbuffered); }
    qint64 bytesAvailable() const override {
        return pending.size() + QNetworkReply::bytesAvailable();
    }
    void push(const QByteArray &data, bool notify = true) {
        pending.append(data);
        if (notify) emit readyRead();
    }
    void complete() { setFinished(true); emit finished(); }
    void abort() override {
        ++aborts;
        setError(QNetworkReply::OperationCanceledError, QStringLiteral("cancelled"));
        complete();
    }
    int aborts = 0;
protected:
    qint64 readData(char *data, qint64 maxSize) override {
        const qint64 size = qMin(maxSize, qint64(pending.size()));
        if (!size) return isFinished() ? -1 : 0;
        std::memcpy(data, pending.constData(), size_t(size));
        pending.remove(0, int(size));
        return size;
    }
private:
    QByteArray pending;
};

struct Result {
    int calls = 0;
    bool oversized = false;
    QByteArray body;
    void attach(FakeReply &reply, qint64 limit) {
        FnpNetwork::readBoundedReply(&reply, &reply, limit,
            [this](bool exceeded, const QByteArray &data) {
                ++calls; oversized = exceeded; body = data;
            });
    }
};
#define CHECK(expr) do { if (!(expr)) { qCritical() << "FAIL" << #expr << __LINE__; return 1; } } while (false)

int main(int argc, char **argv) {
    QCoreApplication app(argc, argv);
    {
        FakeReply reply; Result result; result.attach(reply, 8);
        reply.push("1234"); reply.push("5678"); reply.complete();
        CHECK(result.calls == 1 && !result.oversized && result.body == "12345678");
        CHECK(reply.aborts == 0);
    }
    {
        FakeReply reply; Result result; result.attach(reply, 8);
        reply.push("12345678"); reply.push("9");
        CHECK(result.calls == 1 && result.oversized && result.body.isEmpty());
        CHECK(reply.aborts == 1);
        reply.complete(); CHECK(result.calls == 1);
    }
    {
        FakeReply reply; Result result; result.attach(reply, 8);
        reply.push("123456789");
        CHECK(result.calls == 1 && result.oversized && result.body.isEmpty());
        CHECK(reply.aborts == 1);
    }
    {
        FakeReply reply; Result result; result.attach(reply, 8);
        reply.push("1234"); reply.push("56789", false); reply.complete();
        CHECK(result.calls == 1 && result.oversized && result.body.isEmpty());
        CHECK(reply.aborts == 0);
    }
    {
        FakeReply reply; Result result; result.attach(reply, 8);
        reply.push("1234"); reply.push("5678", false); reply.complete();
        CHECK(result.calls == 1 && !result.oversized && result.body == "12345678");
    }
    {
        FakeReply reply; Result result; result.attach(reply, 8);
        reply.push("1234"); reply.abort();
        CHECK(result.calls == 1 && !result.oversized && reply.error() == QNetworkReply::OperationCanceledError);
    }
    {
        FakeReply reply; Result result;
        reply.push("1234", false); reply.complete(); result.attach(reply, 8);
        QCoreApplication::processEvents(QEventLoop::AllEvents);
        CHECK(result.calls == 1 && !result.oversized && result.body == "1234");
    }
    {
        FakeReply reply; Result result; result.attach(reply, FnpNetwork::LoginResponseLimit);
        for (int i = 0; i < 4; ++i) reply.push(QByteArray(65536, 'x'));
        reply.push("x");
        CHECK(result.calls == 1 && result.oversized && result.body.isEmpty());
    }
    {
        FakeReply reply; Result result; result.attach(reply, FnpNetwork::VaultResponseLimit);
        for (int i = 0; i < 512; ++i) reply.push(QByteArray(65536, 'x'));
        reply.complete();
        CHECK(result.calls == 1 && !result.oversized && result.body.size() == FnpNetwork::VaultResponseLimit);
    }
    qInfo("PASS: 9 bounded-reply scenarios");
    return 0;
}
