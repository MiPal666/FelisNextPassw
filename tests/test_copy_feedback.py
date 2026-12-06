"""Static source wiring and execution of actual QML JS handlers in Node (not GUI tests)."""
from pathlib import Path
import unittest, subprocess, re
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT = Path(__file__).resolve().parents[1]
QML = untranslated((ROOT / 'main.qml').read_text()).split('id: detailPage',1)[1]

class CopyFeedback(unittest.TestCase):
    def test_handler_state_machine(self):
        start = QML.index('function clearNotice()')
        end = QML.index('function togglePassword()',start)
        functions = QML[start:end]
        code = '''const assert = require('assert');
let noticeField='', noticeError='', actionsEnabled=true, recordId='test', copyOk=true, called=[], timerRunning=false;
const noticeTimer={stop(){timerRunning=false},restart(){timerRunning=true}};
const controller={copyRecordField(id,field){called.push([id,field]); return copyOk;}};
''' + functions + '''
assert(!copied('username'));
copy('username'); assert(copied('username') && !copied('password') && timerRunning);
copy('password'); assert(copied('password') && !copied('username') && timerRunning);
copy('url'); assert(copied('url') && !copied('password'));
clearNotice(); assert(!copied('url') && !timerRunning && !noticeField && !noticeError);
copyOk=false; copy('password'); assert(!copied('password') && errorFor('password')==='Nothing to copy' && !errorFor('url'));
copyOk=true; copy('password'); assert(copied('password') && !errorFor('password'));
clearNotice(); actionsEnabled=false; const count=called.length; copy('username'); assert(called.length===count && !noticeField && !timerRunning);
showNotice('url','Cannot open URL'); assert(!copied('url') && errorFor('url')==='Cannot open URL');
'''
        subprocess.run(['node','-e',code],check=True)
    def test_slot_width_independent_of_notice(self):
        slots = re.findall(r'property real reservedWidth: ([^\n]+)',QML)
        self.assertEqual(len(slots),4)
        for slot in slots:
            self.assertIn('implicitWidth',slot)
            self.assertNotRegex(slot,r'notice|copied\(|opacity|visible')
        for prefix in ('user','pass','url','custom'):
            self.assertIn(prefix+'Feedback.reservedWidth',QML)
            self.assertIn('width: Math.max(0, reservedWidth - Theme.paddingSmall)',QML)
    def test_independent_icons_and_feedback(self):
        for field, icon in [('username','userCopyIcon'),('password','passCopyIcon'),('url','urlIcon')]:
            self.assertIn('anchors.fill: '+icon,QML)
            self.assertIn('visible: detail.copied("'+field+'")',QML)
            self.assertIn('opacity: detail.copied("'+field+'") ? 1 : 0',QML)
            self.assertIn('!detail.copied("'+field+'")',QML)
        self.assertEqual(QML.count('text: "Copied"'),4)
        self.assertNotIn('copiedNotice',QML)
    def test_error_only_rows_and_timeout(self):
        for field in ('username','password','url'):
            self.assertIn('text: detail.errorFor("'+field+'"); visible: text.length > 0',QML)
        self.assertIn('interval: 2000; repeat: false; onTriggered: detail.clearNotice()',QML)
        self.assertIn('onVaultChanged: { detail.hidePassword(); detail.clearNotice() }',QML)
        self.assertIn('if (status !== PageStatus.Active) { hidePassword(); clearNotice() }',QML)

if __name__ == '__main__': unittest.main()
