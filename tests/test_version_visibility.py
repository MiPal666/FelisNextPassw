"""Static checks for FNP02; verify visual layout on the device."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
QML = (ROOT / 'main.qml').read_text()
CPP = (ROOT / 'main.cpp').read_text()
SPEC = (ROOT / 'rpm/harbour-felisnextpassw.spec').read_text()

class VersionVisibility(unittest.TestCase):
    def test_only_entry_and_about_display_version(self):
        self.assertEqual(QML.count('buildVersion'), 2)
        self.assertIn('visible: controller.state === "locked" || controller.state === "pinSetup"; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: qsTr("Version ") + buildVersion;', QML)
        about = QML.split('id: aboutPage', 1)[1].split('id: lockSettingsPage', 1)[0]
        self.assertIn('text: qsTr("Version ") + buildVersion', about)
    def test_headers_keep_titles(self):
        self.assertIn('PageHeader { visible: !page.entryScreen; title: "FelisNextPassw" }', QML)
        self.assertIn('PageHeader { title: qsTr("Settings") }', QML)
        self.assertIn('DialogHeader { title: qsTr("Sign out?")', QML)
    def test_version_matches_package(self):
        version = re.search(r'^Version:\s*(\S+)', SPEC, re.M).group(1)
        release = re.search(r'^Release:\s*(\S+)', SPEC, re.M).group(1)
        full = version + '-' + release
        self.assertIn('setApplicationVersion(QStringLiteral("' + full + '"))', CPP)
        self.assertEqual(CPP.count('FelisNextPassw/' + full), 2)

if __name__ == '__main__': unittest.main()
