#pragma once

#include <QByteArray>
#include <QNetworkReply>
#include <QObject>
#include <QTimer>
#include <QtGlobal>
#include <functional>
#include <memory>

namespace FnpNetwork {
constexpr qint64 LoginResponseLimit = 256 * 1024;
constexpr qint64 VaultResponseLimit = 32 * 1024 * 1024;
constexpr qint64 ReplyReadBuffer = 64 * 1024;

using Completion = std::function<void(bool, const QByteArray &)>;

// Bound the bytes delivered by Qt, including transparently decoded content.
// No dependency on Content-Length: chunked and unknown-length replies use
// exactly the same path. The limit is per response, not a process RAM limit.
inline void readBoundedReply(QNetworkReply *reply, QObject *context,
                             qint64 limit, Completion completion) {
    struct State {
        QByteArray body;
        bool oversized = false;
        bool done = false;
    };
    const auto state = std::make_shared<State>();
    const auto drain = [reply, state, limit]() {
        while (!state->oversized && reply->bytesAvailable() > 0) {
            const qint64 remaining = limit - state->body.size();
            if (reply->bytesAvailable() > remaining) {
                state->oversized = true;
                state->body.fill(char(0));
                state->body.clear();
                return;
            }
            const QByteArray chunk = reply->read(qMin(ReplyReadBuffer, remaining));
            if (chunk.isEmpty()) return;
            state->body.append(chunk);
        }
    };
    const auto finish = [state, drain, completion]() {
        if (state->done) return;
        state->done = true;
        drain();
        completion(state->oversized, state->body);
        state->body.fill(char(0));
        state->body.clear();
    };
    QObject::connect(reply, &QNetworkReply::finished, context, finish);
    QObject::connect(reply, &QNetworkReply::readyRead, context, [reply, state, drain]() {
        if (state->done) return;
        drain();
        if (state->oversized && !reply->isFinished()) reply->abort();
    });
    reply->setReadBufferSize(ReplyReadBuffer);
    // Also cover data available before the connections were installed.
    QTimer::singleShot(0, reply, [reply, state, drain, finish]() {
        if (state->done) return;
        if (reply->isFinished()) { finish(); return; }
        drain();
        if (state->oversized && !reply->isFinished()) reply->abort();
    });
}
}
