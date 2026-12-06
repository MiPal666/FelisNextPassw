"""Exercise actual entry handlers with mock header; check new UI wiring.
Silica rendering, focus, menu events and physical gestures require a device.
"""
from pathlib import Path
import subprocess, unittest
ROOT=Path(__file__).resolve().parents[1]
QML=(ROOT/'main.qml').read_text()
class Stage103(unittest.TestCase):
    def test_public_page_header_boundary(self):
        fn=QML.split('function openPublicPage(component)',1)[1].split('onStatusChanged:',1)[0]
        subprocess.run(['node','-e', '''const assert=require('assert');
let calls=[]; const pinFocus={stop(){calls.push('stop')}};
function finishSearchEditing(){calls.push('search')}
const list={headerItem:{clearEntryFocus(){calls.push('clear')}}};
const Qt={inputMethod:{hide(){calls.push('hide')}}};
const pageStack={push(c){calls.push(c)}};
function openPublicPage(component)'''+fn+'''
openPublicPage('about');assert.deepStrictEqual(calls,['stop','search','clear','hide','about']);
calls=[];list.headerItem=null;openPublicPage('reset');assert.deepStrictEqual(calls,['stop','search','hide','reset']);
'''],check=True)
        self.assertIn('list.headerItem.focusPin()',QML)
        self.assertIn('function focusPin() { pinInput.forceActiveFocus() }',QML)
        self.assertIn('function clearEntryFocus() {',QML)
        self.assertIn('page.openPublicPage(signOutDialog)',QML)
    def test_startup_hides_vault_header(self):
        self.assertIn('visible: controller.state === "connected" && !page.restoringDetail',QML)
        self.assertIn('height: visible ? implicitHeight : 0',QML)
        self.assertIn('height: controller.state !== "connected" ? Math.max(0, (list.height - entryContent.height - Theme.paddingLarge)/2) : 0',QML)
    def test_parent_swipe_right(self):
        subprocess.run(['node','-e',(ROOT/'folders.js').read_text()+'''
const assert=require('assert'); const origin=0;
const distance=(x)=>Math.max(0,origin-x);
assert(parentSwipe(distance(-120),5,50));
assert(!parentSwipe(distance(120),5,50));
assert(!parentSwipe(distance(-120),100,50));
assert(!parentSwipe(distance(-10),0,50));
'''],check=True)
        self.assertIn('swipeDistance = Math.max(0, originX - contentX)',QML)
        self.assertIn('swipeDistance = Math.max(swipeDistance, swipeStartX - contentX)',QML)
        self.assertIn('boundsBehavior: Flickable.DragAndOvershootBounds',QML)
    def test_busy_overlay(self):
        self.assertIn('opacity: editor.operationBusy ? 0.15 : 1',QML)
        self.assertIn('enabled: !editor.operationBusy',QML)
        self.assertIn('visible: editor.operationBusy && controller.state === "connected"',QML)
        self.assertIn('editor.saving ? qsTr("Saving to Nextcloud...") : editor.refreshing ? qsTr("Refreshing vault...") : qsTr("Finishing...")',QML)
        self.assertIn('backNavigation: false', QML.split('id: editPage',1)[1].split('id: generatorPage',1)[0])
if __name__=='__main__': unittest.main()
