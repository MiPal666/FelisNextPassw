"""Design/localization wiring and actual folder-picker JS; no Silica runtime."""
from pathlib import Path
import json, re, subprocess, unittest
ROOT = Path(__file__).resolve().parents[1]
QML = (ROOT / 'main.qml').read_text()
CPP = (ROOT / 'main.cpp').read_text()
class Stage10(unittest.TestCase):
    def test_all_qstr_keys(self):
        catalog = json.loads((ROOT / 'translations/cs.json').read_text())
        for path in ROOT.glob('*.qml'):
            for key in re.findall(r'qsTr\("([^"\n]*)"\)', path.read_text()):
                self.assertIn(key, catalog, path.name)
                self.assertTrue(catalog[key])
        self.assertIn('QLocale::Czech', CPP)
        self.assertIn('installTranslator(&translator)', CPP)
        self.assertIn('translations/cs.json', (ROOT / 'resources.qrc').read_text())
        self.assertIn('message.contains("unconfirmed")', CPP)
    def test_folder_picker_tree_and_tag_identity(self):
        js = (ROOT/'folders.js').read_text()
        subprocess.run(['node','-e',js+'''
const assert=require('assert');
const f=[{id:'z',parentId:rootId,label:'Zulu'},{id:'a',parentId:rootId,label:'Alpha'},{id:'c',parentId:'a',label:'Child'},{id:'b',parentId:'a',label:'Before'},{id:'d',parentId:'c',label:'Deep'}];
let allowed=parentChoices(f,'');
assert.deepStrictEqual(pickerRows(f,allowed,[rootId]).map(x=>x.id),[rootId,'a','z']);
assert.deepStrictEqual(pickerRows(f,allowed,[rootId,'a','c']).map(x=>x.id),[rootId,'a','b','c','d','z']);
assert.deepStrictEqual(pickerRows(f,parentChoices(f,'a'),[rootId,'a','c']).map(x=>x.id),[rootId,'z']);
assert(revealSelection(f,[rootId],'d').includes('c'));
assert(revealSelection(f,[rootId],'d').includes('a'));
let tags=[{id:'x',label:'same',color:'#123456'},{id:'y',label:'same',color:'#abcdef'}];
assert.deepStrictEqual(tagItems(tags,['y','x','missing']).map(t=>[t.id,t.color]),[['y','#abcdef'],['x','#123456']]);
'''],check=True)
    def test_ui_security_wiring(self):
        for phrase in ['onAcceptRequested: editor.submit()', 'onCancelRequested: editor.cancelEdit()', 'onAboutToLock: generator.clearCandidate()', 'controller.copyDraftPassword(generator.candidate)', 'detail.recordTagItems = []', 'visible: controller.state === "pinSetup"; text: qsTr("Save PIN")']:
            self.assertIn(phrase,QML)
        self.assertNotIn('felispasswords-test', CPP)
        self.assertIn('if (!canWrite() || qGuiApp->applicationState() != Qt::ApplicationActive)', CPP)
        self.assertNotIn('Dialog {\n            id: editor',QML)
        self.assertIn('property bool acceptEnabled', (ROOT/'ActionHeader.qml').read_text())
if __name__=='__main__': unittest.main()
