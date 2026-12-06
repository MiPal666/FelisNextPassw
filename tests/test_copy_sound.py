"""Static copy-sound wiring checks; playback and system profiles require device QA."""
from pathlib import Path
import unittest
import json
ROOT = Path(__file__).resolve().parents[1]
CPP = (ROOT / 'main.cpp').read_text()
QML = (ROOT / 'main.qml').read_text()

class CopySound(unittest.TestCase):
    def test_preference(self):
        self.assertIn('settings.value("view/soundEnabled", false)', CPP)
        self.assertIn('settings.setValue("view/soundEnabled", value)', CPP)
        self.assertIn('Q_PROPERTY(bool soundEnabled READ soundEnabled WRITE setSoundEnabled NOTIFY soundEnabledChanged)', CPP)
        self.assertIn('checked: controller.soundEnabled', QML)
        self.assertIn('onClicked: controller.soundEnabled = !controller.soundEnabled', QML)
    def test_single_success_path_without_secret_signal(self):
        self.assertEqual(CPP.count('emit copySoundRequested();'), 1)
        self.assertIn('void copySoundRequested();', CPP)
        copy = CPP.split('void copyValue(const QString &value)',1)[1].split('static void wipeRecords',1)[0]
        self.assertIn('if (value.isEmpty()) return;', copy)
        self.assertLess(copy.index('setText(value)'), copy.index('emit copySoundRequested();'))
        self.assertIn('if (m_soundEnabled && QGuiApplication::clipboard()->text() == value)', copy)
        self.assertEqual(CPP.count('copyValue(value);'),3)
    def test_audio_wiring(self):
        self.assertIn('import QtMultimedia 5.0', QML)
        self.assertIn('if (controller.soundEnabled && Qt.application.active)', QML)
        self.assertIn('keyboard_letter.wav', QML)
        self.assertIn('appWindow.copyPlayer.play()', QML)
        self.assertIn('Permissions=Internet;Secrets;Audio', (ROOT/'harbour-felisnextpassw.desktop').read_text())
        self.assertIn('Requires: qt5-qtdeclarative-import-multimedia', (ROOT/'rpm/harbour-felisnextpassw.spec').read_text())
    def test_lazy_player(self):
        audio = QML.split('id: appWindow', 1)[1].split('property var homePage', 1)[0]
        self.assertIn('property var copyPlayer: null', audio)
        self.assertRegex(audio, r'Component\s*\{\s*id: copyPlayerComponent\s*MediaPlayer\s*\{')
        self.assertEqual(QML.count('copyPlayerComponent.createObject('), 1)
        request = audio.split('onCopySoundRequested:', 1)[1].split('onSoundEnabledChanged:', 1)[0]
        self.assertLess(request.index('if (controller.soundEnabled && Qt.application.active)'), request.index('copyPlayerComponent.createObject(appWindow)'))
        self.assertLess(request.index('copyPlayerComponent.createObject(appWindow)'), request.index('appWindow.copyPlayer.play()'))
        disabled = audio.split('onSoundEnabledChanged:', 1)[1]
        self.assertIn('if (!controller.soundEnabled && appWindow.copyPlayer)', disabled)
        self.assertIn('appWindow.copyPlayer.destroy()', disabled)
        self.assertIn('appWindow.copyPlayer = null', disabled)

    def test_localization(self):
        cs = json.loads((ROOT/'translations/cs.json').read_text())
        for key in ('General', 'Sound feedback', 'Play a sound when a value is copied'):
            self.assertIn('qsTr("'+key+'")',QML)
            self.assertTrue(cs[key])

if __name__ == '__main__': unittest.main()
