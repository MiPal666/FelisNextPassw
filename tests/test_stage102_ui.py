"""UI logic tests, not device gesture/layout tests."""
from pathlib import Path
import subprocess, unittest
ROOT=Path(__file__).resolve().parents[1]
QML=(ROOT/'main.qml').read_text()
class Stage102(unittest.TestCase):
    def test_locked_page_guard(self):
        fn=QML.split('function lockedPageNeedsReturn()',1)[1].split('function openTagEditor',1)[0]
        subprocess.run(['node','-e', '''const assert=require('assert');
const controller={state:'locked'},home={},appWindow={homePage:home},pageStack={currentPage:home};
function lockedPageNeedsReturn()'''+fn+'''
assert(!lockedPageNeedsReturn());
pageStack.currentPage={allowedWhileLocked:true}; assert(!lockedPageNeedsReturn());
pageStack.currentPage={}; assert(lockedPageNeedsReturn());
pageStack.currentPage={allowedWhileLocked:false}; assert(lockedPageNeedsReturn());
controller.state='connected'; assert(!lockedPageNeedsReturn());
controller.state='locked'; pageStack.currentPage=null; assert(!lockedPageNeedsReturn());
'''],check=True)
        self.assertEqual(QML.count('readonly property bool allowedWhileLocked: true'),2)
        for p in ('aboutPage','resetPinDialog'):
            self.assertIn('allowedWhileLocked: true',QML.split('id: '+p,1)[1].split('SilicaFlickable',1)[0])
            self.assertIn('page.openPublicPage('+p+')',QML)
        self.assertIn('if (!appWindow.lockedPageNeedsReturn()) return',QML)
        self.assertIn('if (appWindow.lockedPageNeedsReturn())',QML)
    def test_gesture_direction(self):
        subprocess.run(['node','-e',(ROOT/'folders.js').read_text()+'''
const assert=require('assert');
assert.equal(dialogSwipe(100,5,60),1);
assert.equal(dialogSwipe(-100,5,60),-1);
assert.equal(dialogSwipe(20,0,60),0);
assert.equal(dialogSwipe(100,90,60),0);
assert.equal(dialogSwipe(-100,80,60),0);
assert.equal(dialogSwipe(0,150,60),0);
assert.equal(dialogSwipe(NaN,1,60),0);
'''],check=True)
        flick=(ROOT/'ActionFlickable.qml').read_text()
        self.assertIn('if (!view.gestureEnabled || !Qt.application.active) return',flick)
        self.assertIn('requested === 1 && view.acceptEnabled',flick)
        self.assertIn('requested === -1 && view.cancelEnabled',flick)
        editor = QML.split('id: editView', 1)[1].split('acceptEnabled:', 1)[0]
        self.assertIn('gestureEnabled: editor.status === PageStatus.Active && Qt.application.active && editor.canCancel && !pageStack.busy', editor)
        self.assertNotIn('Qt.inputMethod.visible', editor)
        self.assertIn('enabled: !editor.operationBusy', editor)
        self.assertIn('!lengthSlider.down',QML)
        self.assertIn('onCancelRequested: editor.cancelEdit()',QML)
        self.assertIn('onAcceptRequested: editor.submit()',QML)
        self.assertIn('onAcceptRequested: generator.acceptCandidate()',QML)
        self.assertIn('onCancelRequested: generator.cancelCandidate()',QML)
    def test_compact_and_cutout(self):
        self.assertEqual(QML.count('label: ""; labelVisible: false; placeholderText:'),5)
        self.assertIn('id: fields; width: parent.width; spacing: Theme.paddingSmall',QML)
        self.assertIn('Screen.topCutout', (ROOT/'ActionHeader.qml').read_text())
        self.assertIn('<file>ActionFlickable.qml</file>', (ROOT/'resources.qrc').read_text())
if __name__=='__main__': unittest.main()
