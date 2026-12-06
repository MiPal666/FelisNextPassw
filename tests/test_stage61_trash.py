"""Local wiring and JS behavior tests; no live server or Silica runtime."""
from pathlib import Path
import unittest, subprocess
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

root=Path(__file__).resolve().parents[1]
cpp=(root/'main.cpp').read_text(); qml=untranslated((root/'main.qml').read_text()); js=(root/'folders.js').read_text()
class Trash(unittest.TestCase):
    def test_scopes_and_filters(self):
        subprocess.run(['node','-e',js+'''
const assert=require('assert');
const rows=[{label:'Alpha',username:'a',url:'',favorite:true,folderId:rootId,tagIds:['t'],trashed:false},{label:'Beta',username:'b',url:'',favorite:true,folderId:rootId,tagIds:['t'],trashed:true},{label:'Gamma',username:'g',url:'',favorite:false,folderId:rootId,tagIds:[],trashed:true}];
assert.deepStrictEqual(filtered(rows,'',false,false,'',[],'',false).map(r=>r.label),['Alpha']);
assert.deepStrictEqual(filtered(rows,'',true,false,'',[],'',false).map(r=>r.label),['Alpha']);
assert.deepStrictEqual(filtered(rows,'',false,false,rootId,[],'',false).map(r=>r.label),['Alpha']);
assert.deepStrictEqual(filtered(rows,'',false,false,'',[],'t',false).map(r=>r.label),['Alpha']);
assert.deepStrictEqual(filtered(rows,'',false,true,'',[],'',true).map(r=>r.label),['Gamma','Beta']);
assert.deepStrictEqual(filtered(rows,'beta',false,false,'',[],'',true).map(r=>r.label),['Beta']);
const entries=allScopes([],[],[],false,true);assert.equal(entries.filter(x=>x.trash).length,1);
assert.equal(entries.filter(e=>isSelected(e,'',false,'',true))[0].label,'Trash');
assert.equal(entries.filter(e=>isSelected(e,'',false,'',false))[0].label,'All passwords');
assert.deepStrictEqual(scopeRevealRange(entries,'selected','', '',false,'',true),{first:entries.length-1,last:entries.length-1});
'''],check=True)
    def test_server_read_and_partition(self):
        self.assertIn('if (!trash) { m_vaultMessage = "Loading trash..."; emit vaultChanged(); listApi(true); return; }',cpp)
        self.assertIn('obj.value("trashed") != QJsonValue(trash)',cpp)
        self.assertIn('Duplicate record ID; list not displayed.',cpp)
        self.assertIn('\\"criteria\\":{\\"trashed\\":true}',cpp)
    def test_permissions_and_revision(self):
        self.assertIn('r.writable && !r.trashed',cpp)
        self.assertIn('operation == "trash" && !r.trashed',cpp)
        self.assertIn('operation == "purge") && r.trashed',cpp)
        check=cpp.split('void checkLifecycle()',1)[1].split('void verifyPurge',1)[0]
        self.assertIn('obj.value("revision") != m_writeBody.value("revision")',check)
        self.assertIn('!ordinaryRecord(obj, m_lifecycle != "trash")',check)
        self.assertLess(check.index('No request sent.'),check.index('m_writeSent = true'))
    def test_one_write_and_readback(self):
        check=cpp.split('void checkLifecycle()',1)[1].split('void checkWriteRevision()',1)[0]
        self.assertEqual(check.count('m_writeSent = true'),1)
        self.assertEqual(check.count('"password/delete"'),1)
        self.assertIn('if (!ack) { endWrite(false',check)
        self.assertIn('if (!trash) verifyPurge(true)',check)
        self.assertIn('o.value("id").toString() == m_writeId',check)
        self.assertIn('Restored to a different folder',check)
        self.assertIn('obj.value("trashed") != QJsonValue(m_lifecycle == "trash")',check)
    def test_confirmation_and_navigation(self):
        self.assertIn('menu: ContextMenu',qml)
        self.assertIn('operation !== "purge" || permanent.checked',qml)
        self.assertIn('controller.changeRecordState(id, revision, operation)',qml)
        self.assertIn('pageStack.replaceAbove(appWindow.homePage, detailPage, appWindow.detailProperties(r))',qml)
        self.assertIn('editingExisting = recordId.length > 0',qml)
        self.assertIn('lifecycleNavigation.stop(); appWindow.lifecycleBusy = false',qml)
        self.assertIn('confirmation.revision = ""',qml)
if __name__=='__main__': unittest.main()
