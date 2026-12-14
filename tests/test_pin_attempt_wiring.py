"""Source-level regression guards; runtime persistence faults require a fixture."""
from pathlib import Path
import unittest

CPP = (Path(__file__).resolve().parents[1] / "main.cpp").read_text()


def section(start, end):
    return CPP.split(start, 1)[1].split(end, 1)[0]


class PinAttemptWiring(unittest.TestCase):
    def setUp(self):
        self.unlock = section("Q_INVOKABLE void unlockPin(", "Q_INVOKABLE void lockNow(")
        self.guard = "if (!persistPinWait()) { pinPersistenceError(); return; }"
        self.reset = "if (!resetPinWait()) { pinPersistenceError(); return; }"

    def test_charge_before_decryption(self):
        self.assertLess(self.unlock.index("m_failedPins = std::min"), self.unlock.index(self.guard))
        self.assertLess(self.unlock.index(self.guard), self.unlock.index("FnpPin::open("))

    def test_wrong_pin_restarts_delay(self):
        rejected = self.unlock.split("if (!ok)", 1)[1].split("QByteArray json", 1)[0]
        self.assertLess(rejected.index("m_retryUntil ="), rejected.index(self.guard))
        self.assertLess(rejected.index(self.guard), rejected.index("updatePinWait()"))

    def test_success_requires_persisted_reset(self):
        self.assertLess(self.unlock.index(self.reset), self.unlock.index('connected("PIN verified.'))
        write = section("void writeSecret(", "void deleteSecret()")
        self.assertEqual(write.count(self.reset), 2)
        self.assertEqual(write.count('connected("PIN-protected session saved.")'), 2)

    def test_settings_errors_are_checked(self):
        persist = section("bool persistPinWait()", "bool resetPinWait()")
        self.assertIn("settings.sync()", persist)
        self.assertIn("settings.status() != QSettings::NoError", persist)
        self.assertIn("return syncViewSettings(settings)", persist)

    def test_failed_reset_keeps_attempt_state(self):
        reset = section("bool resetPinWait()", "void pinPersistenceError()")
        self.assertIn("m_failedPins = previousFailures; m_retryUntil = previousDeadline;", reset)
        self.assertLess(reset.index("return false;"), reset.index("m_pinWaiting = false"))

    def test_error_discards_sensitive_state_without_deleting_secrets(self):
        error = section("void pinPersistenceError()", "void updatePinWait()")
        for operation in ("forgetToken()", "wipePinMaterial()", "m_network.clearAccessCache()", 'set("readError"'):
            self.assertIn(operation, error)
        self.assertNotIn("deleteSecret(", error)
        self.assertNotIn("removeSecret(", error)


if __name__ == "__main__":
    unittest.main()
