"""Static source wiring checks; not a QML parser or on-device UI test."""
from pathlib import Path
import unittest
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT = Path(__file__).resolve().parents[1]
QML = untranslated((ROOT / 'main.qml').read_text()).split('id: detailPage', 1)[1]
CPP = (ROOT / 'main.cpp').read_text()
class DetailWiring(unittest.TestCase):
    def test_copy_targets(self):
        self.assertIn('onClicked: detail.copy("username")', QML)
        self.assertIn('onClicked: detail.copy("password")', QML)
        self.assertIn('onPressAndHold: detail.copy("url")', QML)
        self.assertIn('controller.copyRecordField(recordId, field)', QML)
    def test_reveal_separate(self):
        self.assertIn('anchors.right: eyeButton.left', QML)
        self.assertIn('onClicked: detail.togglePassword()', QML)
        self.assertIn('controller.passwordForRecord(recordId)', QML)
        self.assertIn('interval: 15000', QML)
    def test_unlocked_guard(self):
        self.assertIn('controller.state === "connected" && !controller.vaultBusy && !appWindow.lifecycleBusy && status === PageStatus.Active', QML)
        self.assertIn('if (!actionsEnabled) return', QML)
        self.assertIn('if (m_state != "connected" || m_vaultBusy || id.isEmpty()) return {};', CPP)
    def test_url_guard(self):
        self.assertIn('controller.openRecordUrl(detail.recordId)', QML)
        self.assertIn('url.scheme() != "https" && url.scheme() != "http"', CPP)
        self.assertIn('!url.userInfo().isEmpty()', CPP)
    def test_clipboard_timeout(self):
        self.assertIn('QTimer::singleShot(30000', CPP)
        self.assertIn('clipboard()->text() == m_copied', CPP)
    def test_lock(self):
        self.assertIn('onClicked: controller.lockNow()', QML)
        self.assertIn('detail.revealedPassword', QML)
        self.assertIn('detail.recordId = ""; detail.recordRow = -1', QML)
        self.assertIn('onActiveChanged: if (!Qt.application.active) { detail.hidePassword(); detail.clearNotice() }', QML)
if __name__ == '__main__':
    unittest.main()
