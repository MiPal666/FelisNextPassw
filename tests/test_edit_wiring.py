"""Static source wiring + execution of QML JavaScript handlers, not C++ or GUI tests."""
from pathlib import Path
import subprocess, unittest
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT = Path(__file__).resolve().parents[1]
CPP = (ROOT / 'main.cpp').read_text()
QML = untranslated((ROOT / 'main.qml').read_text())
EDITOR = QML.split('id: editPage', 1)[1]

class EditWiring(unittest.TestCase):
    def test_submit_handler(self):
        submit = EDITOR[EDITOR.index('function submit()'):EDITOR.index('function cancelConfirmed()')]
        code = '''const assert=require('assert');
let editingEnabled=true, saving=false, errorMessage='', calls=[], response='';
let recordId='r', revision='rev', folderId='f', tagIds=['t'];
const titleEdit={text:'Title'}, userEdit={text:'user'}, passEdit={text:'synthetic'}, urlEdit={text:'https://example.com'}, notesEdit={text:'note'}, favoriteEdit={checked:true}, showPassword={checked:true};
const Qt={application:{active:true}}; const controller={canWrite:true, validRecordUrl(value){return value!=="invalid"}, saveRecord(...args){calls.push(args);return response;}};
function hideKeyboard(){}
''' + submit + '''
submit(); assert(saving && !showPassword.checked); assert.deepStrictEqual(calls[0],['r','rev','Title','user','synthetic','https://example.com','note',true,'f',['t']]);
saving=false; response='Invalid'; submit(); assert(!saving && errorMessage==='Invalid');
editingEnabled=false; submit(); assert.equal(calls.length,2);
editingEnabled=true; controller.canWrite=false; submit(); assert.equal(calls.length,2);
controller.canWrite=true; Qt.application.active=false; submit(); assert.equal(calls.length,2);
Qt.application.active=true; urlEdit.text='invalid'; submit(); assert.equal(calls.length,2); assert(!saving);
urlEdit.text=''; response=''; submit(); assert.equal(calls.length,3); assert(saving);
'''
        subprocess.run(['node','-e',code],check=True)
    def test_tag_selection_handler(self):
        fn = EDITOR[EDITOR.index('function toggleTag(id)'):EDITOR.index('function submit()')]
        code = '''const assert=require('assert'); let tagIds=['one'], editingEnabled=true, dirty=false;
function markDirty(){dirty=true;}
''' + fn + '''
const old=tagIds; toggleTag('two'); assert.deepStrictEqual(tagIds,['one','two']); assert.deepStrictEqual(old,['one']);
assert(dirty); toggleTag('one'); assert.deepStrictEqual(tagIds,['two']);
editingEnabled=false; toggleTag('three'); assert.deepStrictEqual(tagIds,['two']);
'''
        subprocess.run(['node','-e',code],check=True)
    def test_account_and_validation(self):
        guard = CPP.split('bool canWrite()',1)[1].split('QString writeWarning()',1)[0]
        for condition in ['m_state == "connected"', '!m_user.isEmpty()', "!m_user.contains(':')", '!m_token.isEmpty()', 'm_vaultReady', '!m_vaultBusy', 'm_writeWarning.isEmpty()']:
            self.assertIn(condition, guard)
        self.assertNotIn('felispasswords-test', guard)
        self.assertIn('!canWrite() || qGuiApp->applicationState() != Qt::ApplicationActive',CPP)
        self.assertIn('label.trimmed().isEmpty() || password.isEmpty()',CPP)
        self.assertIn('!known || tagIds.contains(tag)',CPP)
        self.assertIn('if (!folderKnown) return',CPP)
    def test_revision_and_preserved_fields(self):
        self.assertIn('revision.isEmpty() || revision != r.revision',CPP)
        self.assertIn('body.insert("revision", revision)',CPP)
        self.assertIn('api("password/show", true',CPP)
        self.assertIn('obj.value("revision") != m_writeBody.value("revision")',CPP)
        self.assertIn('!sameTags(currentTags, m_expectedTags)',CPP)
        self.assertIn('body.insert("customFields", r.customFields)',CPP)
        self.assertIn('if (!sameTags(r.tagIds, tagIds))',CPP)
        self.assertNotIn('tagArray.append(root)',CPP)
        self.assertIn('body.insert("tags", tagArray)',CPP)
    def test_write_guard_and_http(self):
        self.assertIn('obj.value("editable") == QJsonValue(true)',CPP)
        self.assertIn('obj.value("shared") == QJsonValue(false)',CPP)
        self.assertIn('obj.value("share").isNull()',CPP)
        self.assertIn('obj.value("cseType").toString() == "none"',CPP)
        self.assertIn('sendCustomRequest(request, (action == "password/delete" || action == "folder/delete" || action == "tag/delete") ? "DELETE" : "PATCH", data)',CPP)
        self.assertIn('data->setParent(reply)',CPP)
        self.assertIn('code == (update ? 200 : 201)',CPP)
        self.assertIn('update ? "password/update" : "password/create"',CPP)
    def test_lock_and_uncertain_result(self):
        lock=CPP.split('Q_INVOKABLE void lockNow()',1)[1].split('Q_INVOKABLE void resetLocked()',1)[0]
        self.assertIn('clearWrite();',lock)
        self.assertIn('++m_apiGeneration',lock)
        self.assertIn('reply->abort()',lock)
        self.assertIn('Result unknown',lock)
        self.assertIn('clearWrite(); m_vaultReady = false; m_vaultBusy = false;',CPP)
        self.assertIn('!m_vaultBusy && m_writeWarning.isEmpty()',CPP)
        self.assertIn('editor.clearDraft(); editor.errorMessage = ""; editor.saving = false',EDITOR)
        self.assertIn('editor.retryBlocked = true',EDITOR)
        self.assertIn('backNavigation: false',EDITOR)
        self.assertIn('onCancelRequested: editor.cancelEdit()',EDITOR)
        self.assertIn('text: "Unsaved changes will be lost when the application locks."',EDITOR)
    def test_navigation(self):
        self.assertIn('text: "New password"',QML)
        self.assertIn('pageStack.push(editPage)',QML)
        self.assertIn('pageStack.push(editPage, {recordId: detail.recordId, returnDetail: detail})',QML)
        self.assertIn('editor.refreshAfterWrite(savedId)',EDITOR)
        self.assertIn('controller.refresh()',EDITOR.split('function refreshAfterWrite(id)',1)[1].split('Timer {',1)[0])
        self.assertIn('pageStack.push(discardEditDialog',EDITOR)

if __name__ == '__main__': unittest.main()
