"""Source wiring checks; API calls and Silica gestures still require a device."""
from pathlib import Path
import unittest
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

root=Path(__file__).resolve().parents[1]
cpp=(root/'main.cpp').read_text(); qml=untranslated((root/'main.qml').read_text())
class Stage73(unittest.TestCase):
    def test_api_read_tree(self):
        fn=cpp.split('void listTrashContents(int index)',1)[1].split('void finishLists()',1)[0]
        self.assertIn('"model+folders+passwords+password-tags"',fn)
        self.assertIn('api("folder/show", true',fn)
        self.assertIn('listTrashContents(index + 1)',fn)
        self.assertIn('o.value("revision").toString() != expected.revision',fn)
        self.assertIn('child.value("parent").toString() != expected.id',fn)
        self.assertIn('child.value("folder").toString() != expected.id',fn)
        self.assertIn('Duplicate or cyclic trash folder',fn)
        self.assertIn('Cycle in trash hierarchy',fn)
        self.assertIn('!r.trashed || r.folderId != expected.id || r.revision',fn)
        self.assertNotIn('"folder/delete"',fn)
    def test_inherited_read_only(self):
        self.assertIn('!inherited && ordinaryRecord(obj, trash)',cpp)
        self.assertIn('r.writable && !r.trashed && !r.inheritedTrash',cpp)
        self.assertIn('r.writable && !r.inheritedTrash',cpp)
        self.assertIn('f.value("inheritedTrash").toBool()',cpp)
        self.assertIn('recordTrashed: !!(r.trashed || r.inheritedTrash)',qml)
        self.assertIn('menu: modelData.inheritedTrash || page.inTrashTag ? null : recordContext',qml)
        self.assertIn('detail.recordTrashed && !detail.recordInheritedTrash',qml)
    def test_only_publish_after_close(self):
        fn=cpp.split('void finishLists()',1)[1].split('bool m_usingLegacy',1)[0]
        self.assertLess(fn.index('if (!closed)'),fn.index('m_records.swap'))
        self.assertIn('m_trashFolders.swap(m_pendingTrashFolders)',fn)
        self.assertIn('wipeRecords(m_pendingRecords)',fn)
        self.assertIn('wipeRecords(m_records); wipeRecords(m_pendingRecords)',cpp)
        self.assertIn('if (generation != m_apiGeneration)',cpp)
    def test_navigation(self):
        self.assertIn('page.selectTrash(modelData.id)',qml)
        self.assertIn('Folders.parentScope(controller.folders, controller.trashFolders, folderId, trashOnly)',qml)
        self.assertIn('if (trashOnly) selectTrash(parentId)',qml)
        self.assertIn('else selectFolder(parentId, false)',qml)
        self.assertIn('text: page.inTrashTag ? "Back to trash" : "Parent folder"',qml)
        self.assertIn('appWindow.homePage.cancelParentSwipe()',qml)
        self.assertIn('page.folderId === sourceFolder && page.trashOnly === sourceTrash',qml)
    def test_sort_shared(self):
        self.assertIn('folderOptions = Folders.parentChoices(fs, "")',qml)
        self.assertIn('choices = Folders.parentChoices(controller.folders, folderId)',qml)
if __name__=='__main__': unittest.main()
