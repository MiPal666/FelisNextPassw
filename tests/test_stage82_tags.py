"""Read-only tag trash view and preservation wiring; live API still needs testing."""
from pathlib import Path
import unittest, subprocess
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

root=Path(__file__).resolve().parents[1]
cpp=(root/'main.cpp').read_text(); qml=untranslated((root/'main.qml').read_text()); js=(root/'folders.js').read_text()
class Stage82(unittest.TestCase):
    def test_trash_view(self):
        subprocess.run(['node','-e',js+'''
const assert=require('assert');
const rs=[{recordId:'a',label:'Alpha',username:'root',url:'',trashed:false},{recordId:'b',label:'Beta',username:'user',url:'',trashed:true},{recordId:'c',label:'Gamma',username:'user',url:'',inheritedTrash:true},{recordId:'d',label:'Delta',username:'user',url:''}];
const tags=[{id:'t',trashed:true,passwordIds:['c','b','a','unknown']},{id:'u',trashed:true,passwordIds:['d']},{id:'v',trashed:false,passwordIds:['d']}];
assert.deepStrictEqual(trashTagRecords(rs,tags,'t','',false).map(r=>r.recordId),['a','b','c']);
assert.deepStrictEqual(trashTagRecords(rs,tags,'t','',true).map(r=>r.recordId),['c','b','a']);
assert.deepStrictEqual(trashTagRecords(rs,tags,'t','ROOT',false),[rs[0]]);
assert.deepStrictEqual(trashTagRecords(rs,tags,'t','beta',false),[rs[1]]);
assert.deepStrictEqual(trashTagRecords(rs,tags,'u','',false),[rs[3]]);
assert.deepStrictEqual(trashTagRecords(rs,tags,'v','',false),[]);
assert.deepStrictEqual(trashTagRecords(rs,tags,'missing','',false),[]);
assert.equal(rs[0].trashed,false); assert.equal(rs[1].trashed,true); assert.equal(rs[2].inheritedTrash,true);
'''],check=True)
    def test_payload_preserves_hidden(self):
        fn=cpp.split('void checkDeletedTagRelations()',1)[1].split('void verifyDeletedTagRelations',1)[0]
        for x in ['parseTags(doc, true, tags, true)', 'FnpTags::preserveDeleted(m_requestedTags, m_expectedTags, tags, m_writeId, merged, m_preservedTrashTags)', 'for (const auto &id : merged) payload.append(id.isEmpty() ? QStringLiteral("") : id)', 'm_writeBody.insert("tags", payload)']:
            self.assertIn(x,fn)
        self.assertLess(fn.index('m_writeBody.insert("tags", payload)'),fn.index('sendWrite();'))
        self.assertEqual(fn.count('sendWrite();'),1)
    def test_hidden_readback(self):
        fn=cpp.split('void verifyDeletedTagRelations',1)[1].split('void verifyUnconfirmedUpdate',1)[0]
        self.assertIn('!sameTags(actual, m_preservedTrashTags)',fn)
        self.assertIn('tag.passwordIds.contains(m_writeId)',fn)
        self.assertNotIn('sendWrite()',fn)
        self.assertIn('if (m_writeBody.contains("tags")) verifyDeletedTagRelations(diagnostic, confirmed);',cpp)
        self.assertIn('if (update && m_writeBody.contains("tags"))',cpp)
    def test_cleanup_and_parse(self):
        for f in ['clearWrite()', 'endWrite(bool success']:
            self.assertIn('m_preservedTrashTags.clear()',cpp.split('void '+f,1)[1].split('\n    }',1)[0])
        self.assertIn('passwordIds.contains(v.toString())',cpp)
        self.assertIn('if (!ids.isArray()) return false;',cpp)
        self.assertIn('parseTags(doc, trash, target, trash)',cpp)
    def test_ui_read_only_scope(self):
        for x in ['page.selectTrashTag(modelData.id)', 'page.inTrashTag ? Folders.trashTagRecords', 'trashOnly ? controller.trashTags : controller.tags', 'if (inTrashTag) { finishSearchEditing(); restoreSearch(""); selectTrash(""); return }', 'page.tagId === sourceTag', 'menu: modelData.inheritedTrash || page.inTrashTag ? null : recordContext', 'visible: !detail.trashTagView && !detail.recordTrashed', 'visible: !detail.trashTagView && detail.recordTrashed', 'text: "Restore tag"; visible: controller.state === "connected" && page.inTrashTag', 'text: "Delete tag permanently"; visible: controller.state === "connected" && page.inTrashTag']:
            self.assertIn(x,qml)
if __name__=='__main__': unittest.main()
