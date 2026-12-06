"""Tag management wiring and executable JS tests; not an integration test."""
from pathlib import Path
import unittest, subprocess
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

root=Path(__file__).resolve().parents[1]
cpp=(root/'main.cpp').read_text(); qml=untranslated((root/'main.qml').read_text()); js=(root/'folders.js').read_text()
class Stage81(unittest.TestCase):
    def test_colors(self):
        subprocess.run(['node','-e',js+'''
const assert=require('assert');
for(const c of ['#000000','#ffffff','#aAbB01'])assert(validTagColor(c));
for(const c of ['','#fff','red','#12345678','#123456\\n','#12x456',null,7])assert(!validTagColor(c));
assert.equal(allScopes([],[],[{id:'t',label:'X',color:'#abcdef'}],true)[4].color,'#abcdef');
'''],check=True)
    def test_trash_tag_rows(self):
        subprocess.run(['node','-e',js+'''
const assert=require('assert'); const ts=[{id:'a',label:'Alpha',trashed:true},{id:'b',label:'Beta',trashed:true},{id:'c',label:'Active',trashed:false}];
assert.deepStrictEqual(trashTagRows(ts,'',true,'',false).map(t=>t.id),['a','b']);
assert.deepStrictEqual(trashTagRows(ts,'',true,'',true).map(t=>t.id),['b','a']);
assert.deepStrictEqual(trashTagRows(ts,'',true,'BE',false).map(t=>t.id),['b']);
assert.deepStrictEqual(trashTagRows(ts,'f',true,'',false),[]);
assert.deepStrictEqual(trashTagRows(ts,'',false,'',false),[]);
'''],check=True)
    def test_tag_read_and_lock(self):
        for x in ['m_trashTags.swap(m_pendingTrashTags)', 'm_trashTags.clear()', 'm_pendingTrashTags.clear()', 'listTagsApi(true)', 'Duplicate tag ID; list not displayed.']:
            self.assertIn(x,cpp)
        self.assertIn('tagForm.initialColor = ""',qml)
        self.assertIn('tagConfirm.tagLabel = ""',qml)
    def test_preflight(self):
        check=cpp.split('void checkTagWrite()',1)[1].split('void sendTagWrite()',1)[0]
        for x in ['!ordinaryTag(o, trash)', 'o.value("revision") != m_writeBody.value("revision")', 'qGuiApp->applicationState() != Qt::ApplicationActive','m_writeBody.insert("favorite", o.value("favorite"))']:
            self.assertIn(x,check)
    def test_one_write_and_readback(self):
        check=cpp.split('void sendTagWrite()',1)[1].split('bool m_descending',1)[0]
        self.assertEqual(check.count('m_writeSent = true'),1)
        self.assertIn('|| m_writeSent',check)
        self.assertIn('verifyTagPurge(false)',check)
        self.assertIn('if (!trash) verifyTagPurge(true)',check)
        self.assertIn('o.value("color").toString().compare',check)
        self.assertIn('!ordinaryTag(o, m_lifecycle == "tag-trash")',check)
        self.assertNotIn('sendTagWrite()',check)
    def test_no_hidden_relation_loss(self):
        check=cpp.split('void checkDeletedTagRelations()',1)[1].split('void verifyDeletedTagRelations',1)[0]
        self.assertIn('model+password-ids',check)
        self.assertIn('FnpTags::preserveDeleted',check)
        self.assertIn('No write sent.',check)
        self.assertIn('if (m_writeBody.contains("tags")) checkDeletedTagRelations();',cpp)
        self.assertLess(check.index('FnpTags::preserveDeleted'),check.index('sendWrite();'))
    def test_ui_routes(self):
        self.assertIn('operation !== "purge" || permanentTag.checked',qml)
        self.assertIn('!modelData.isFolder && !modelData.isTag',qml)
        self.assertIn('Folders.trashTagRows(controller.trashTags',qml)
        self.assertIn('controller.changeTagState(id, revision, operation)',qml)
        self.assertIn('controller.saveTag(tagId, revision, tagName.text, tagColor.text)',qml)
        self.assertIn('pageStack.push(tagManagementPage)',qml)
if __name__=='__main__': unittest.main()
