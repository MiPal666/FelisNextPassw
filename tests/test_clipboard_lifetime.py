"""Static source wiring checks; runtime clipboard tests require a Sailfish device."""
from pathlib import Path
import unittest

CPP = (Path(__file__).resolve().parents[1] / 'main.cpp').read_text()

class ClipboardLifetime(unittest.TestCase):
    def test_explicit_lock_clears_even_if_already_locked(self):
        manual = CPP.split('Q_INVOKABLE void lockNow() {', 1)[1].split('private:', 1)[0]
        self.assertIn('clearCopied();\n        lockVault();', manual)
        vault = CPP.split('void lockVault() {', 1)[1].split('public:', 1)[0]
        self.assertNotIn('clearCopied()', vault)
        self.assertIn('clearRecords();', vault)
        self.assertIn('forgetToken();', vault)
    def test_background_lock_preserves_only_with_known_safe_state(self):
        bg = CPP.split('void applicationStateChanged(', 1)[1].split('void connected(', 1)[0]
        self.assertIn('if (!monitorReady() || m_screenOff || m_tkLocked) lockNow();', bg)
        self.assertIn('else if (m_lockSeconds == 0) lockVault();', bg)
        self.assertIn('else if (now - m_backgroundSince >= qint64(m_lockSeconds)*1000) lockVault();', bg)
        timer = CPP.split('connect(&m_backgroundTimer, &QTimer::timeout', 1)[1].split('});', 1)[0]
        self.assertIn('if (!monitorReady() || m_screenOff || m_tkLocked) lockNow();', timer)
        self.assertIn('else lockVault();', timer)
    def test_device_signals_and_exit(self):
        for start,end in [('void displayChanged(', 'void tkChanged('), ('void tkChanged(', 'private:')]:
            self.assertIn('lockNow();', CPP.split(start,1)[1].split(end,1)[0])
        self.assertIn('&QCoreApplication::aboutToQuit, this, &Controller::clearCopied', CPP)
    def test_original_timeout_and_unrelated_clipboard(self):
        self.assertIn('QTimer::singleShot(30000, this', CPP)
        self.assertIn('if (generation == m_copyGeneration) clearCopied();', CPP)
        self.assertIn('QGuiApplication::clipboard()->text() == m_copied', CPP)
        self.assertIn('++m_copyGeneration;', CPP)
    def test_record_copy_only_active(self):
        copy = CPP.split('Q_INVOKABLE bool copyRecordField(',1)[1].split('Q_INVOKABLE QVariantList',1)[0]
        self.assertIn('applicationState() != Qt::ApplicationActive',copy)

if __name__ == '__main__': unittest.main()
