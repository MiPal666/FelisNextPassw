"""Source-level checks supplement, but do not replace, native Qt/Secrets tests."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
CPP = (ROOT / "main.cpp").read_text()
READER = (ROOT / "security/boundedreply.h").read_text()
POLICY = (ROOT / "security/networkpolicy.h").read_text()


def section(start, end):
    return CPP.split(start, 1)[1].split(end, 1)[0]


class MaintenanceWiring(unittest.TestCase):
    def test_both_native_paths_use_bounded_reader(self):
        send = section("void send(", "void schedulePoll()")
        api = section("void api(", "void closeApi(")
        for part, limit in ((send, "LoginResponseLimit"), (api, "VaultResponseLimit")):
            self.assertIn("FnpNetwork::readBoundedReply(reply, this, FnpNetwork::" + limit, part)
            self.assertNotIn("readAll()", part)
            self.assertLess(part.index("if (oversized)"), part.index("QJsonDocument::fromJson(body"))
            self.assertIn("callback(0, false,", part)
            self.assertIn("FnpNetwork::configureRequest(request)", part)
            self.assertLess(part.index("sameOrigin(m_base, url)"), part.index('setRawHeader("Authorization"'))
        self.assertLess(api.index("generation != m_apiGeneration"), api.index("if (oversized)"))

    def test_reader_counts_received_bytes(self):
        self.assertIn("limit - state->body.size()", READER)
        self.assertIn("reply->bytesAvailable() > remaining", READER)
        self.assertIn("setReadBufferSize(ReplyReadBuffer)", READER)
        self.assertIn("reply->abort()", READER)
        self.assertIn("state->done", READER)

    def test_https_origin_and_redirect_policy(self):
        self.assertIn('url.scheme().compare("https", Qt::CaseInsensitive)', POLICY)
        self.assertIn("a.port(443) == b.port(443)", POLICY)
        self.assertIn("a.host().compare(b.host(), Qt::CaseInsensitive)", POLICY)
        self.assertIn("FollowRedirectsAttribute, false", POLICY)
        self.assertNotIn("ignoreSslErrors", CPP + POLICY)
        self.assertNotIn("VerifyNone", CPP + POLICY)

    def test_lock_during_store_discards_plaintext(self):
        lock = section("void lockVault()", "Q_INVOKABLE void resetLocked()")
        protect = section("void protectTransition()", "void set(")
        connected = section("void connected(", "bool persistPinWait()")
        self.assertIn("protectTransition();", lock)
        working = protect.split('if (m_state == "working")', 1)[1].split('if (m_state == "pinSetup"', 1)[0]
        self.assertIn("forgetToken();", working)
        self.assertIn("m_network.clearAccessCache();", working)
        self.assertIn("return;", working)
        self.assertLess(connected.index("m_token.isEmpty()"), connected.index('set("connected"'))
        self.assertIn('set("locked"', connected)

    def test_store_verifies_before_legacy_cleanup(self):
        store = section("void writeSecret(", "void deleteSecret()")
        self.assertLess(store.index("verify->secret().data() == payload"), store.index("removeSecret(true"))
        self.assertLess(store.index("if (!verified)"), store.index("removeSecret(true"))
        self.assertIn("if (!resetPinWait()) { pinPersistenceError(); return; }", store)
        self.assertIn("SecretAlreadyExistsError", store)


if __name__ == "__main__":
    unittest.main()
