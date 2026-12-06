"""Folder UI logic and mutation wiring; not a live API or Silica integration test."""
from pathlib import Path
import unittest, subprocess
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

root=Path(__file__).resolve().parents[1]
cpp=(root/'main.cpp').read_text(); qml=untranslated((root/'main.qml').read_text()); js=(root/'folders.js').read_text()
class FolderManagement(unittest.TestCase):
    def test_parent_choices(self):
        subprocess.run(['node','-e',js+'''
const assert=require('assert');
const fs=[{id:'a',label:'A',parentId:rootId},{id:'b',label:'B',parentId:'a'},{id:'c',label:'C',parentId:'b'},{id:'d',label:'D',parentId:rootId},{id:'o',label:'Orphan',parentId:'bad'},{id:'cycle',label:'Cycle',parentId:'cycle'}];
assert.deepStrictEqual(parentChoices(fs,'a').map(f=>f.id),[rootId,'d']);
assert.deepStrictEqual(parentChoices(fs,'b').map(f=>f.id),[rootId,'a','d']);
assert.deepStrictEqual(parentChoices(fs,'').map(f=>f.id),[rootId,'a','b','c','d']);
assert.deepStrictEqual(parentChoices(fs,'d').map(f=>f.id),[rootId,'a','b','c']);
'''],check=True)
    def test_folder_rows_and_counts(self):
        subprocess.run(['node','-e',js+'''
const assert=require('assert');
const fs=[{id:'a',label:'Alpha',parentId:rootId},{id:'b',label:'Beta',parentId:'a'},{id:'c',label:'Charlie',parentId:'b'},{id:'d',label:'Delta',parentId:rootId}];
const ts=[{id:'t',label:'Trashed',parentId:'a',trashed:true}];
const rs=[{folderId:'a'},{folderId:'b'},{folderId:'c'},{folderId:'t',trashed:true},{folderId:'d'}];
assert.deepStrictEqual(folderRows(fs,ts,'',false,'',false),[]);
assert.deepStrictEqual(folderRows(fs,ts,rootId,false,'',false).map(f=>f.id),['a','d']);
assert.deepStrictEqual(folderRows(fs,ts,rootId,false,'',true).map(f=>f.id),['d','a']);
assert.deepStrictEqual(folderRows(fs,ts,'a',false,'be',false).map(f=>f.id),['b']);
assert.deepStrictEqual(folderRows(fs,ts,'',true,'',false).map(f=>f.id),['t']);
assert.deepStrictEqual(folderRows(fs,ts,'',true,'missing',false),[]);
assert.deepStrictEqual(visibleContents(fs.concat(ts),rs,'a'),{folders:3,records:4});
'''],check=True)
    def test_backend_parent_and_revision_guards(self):
        check=cpp.split('void checkFolderWrite()',1)[1].split('void sendFolderWrite()',1)[0]
        self.assertIn('parseFolders(doc, false, live)',check)
        self.assertIn('validParent(live, m_writeId',check)
        self.assertIn('o.value("revision") != m_writeBody.value("revision")',check)
        self.assertIn('qGuiApp->applicationState() != Qt::ApplicationActive',check)
        self.assertIn('parent == id || seen.contains(parent)',cpp)
        self.assertIn('id == rootFolder()',cpp)
        self.assertIn('m_writeBody.insert("favorite", o.value("favorite"))',check)
    def test_mutation_single_and_readback(self):
        check=cpp.split('void sendFolderWrite()',1)[1].split('struct Tag',1)[0]
        self.assertEqual(check.count('m_writeSent = true'),1)
        self.assertIn('|| m_writeSent',check)
        self.assertIn('verifyFolderPurge(false)',check)
        self.assertIn('if (!trash) verifyFolderPurge(true)',check)
        self.assertIn('o.value("parent") != m_writeBody.value("parent")',check)
        self.assertIn('o.value("label") != m_writeBody.value("label")',check)
        self.assertIn('!ordinaryFolder(o, m_lifecycle == "folder-trash")',check)
        self.assertIn('if (!ack) { endWrite(false',check)
        self.assertNotIn('sendFolderWrite()',check)
    def test_trash_loading_and_lock(self):
        self.assertIn('listFoldersApi(true)',cpp)
        self.assertIn('m_trashFolders.swap(m_pendingTrashFolders)',cpp)
        self.assertIn('m_trashFolders.clear()',cpp)
        self.assertIn('m_pendingTrashFolders.clear()',cpp)
        self.assertIn('folderForm.choices = []',qml)
        self.assertIn('folderConfirm.folderLabel = ""',qml)
    def test_context_and_confirmation(self):
        self.assertIn('text: "New subfolder"',qml)
        self.assertIn('text: "New folder"',qml)
        self.assertIn('Folders.folderRows(controller.folders, controller.trashFolders',qml)
        self.assertIn('operation !== "purge" || permanentFolder.checked',qml)
        self.assertIn('including contents not shown here',qml)
        self.assertIn('Hidden or unavailable items are not counted',qml)
        self.assertIn('controller.changeFolderState(id, revision, operation)',qml)
        self.assertIn('Folders.parentChoices(controller.folders, folderId)',qml)
if __name__=='__main__': unittest.main()
