from pathlib import Path
import unittest, subprocess
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT = Path(__file__).resolve().parents[1]
CPP = (ROOT / 'main.cpp').read_text()
QML = untranslated((ROOT / 'main.qml').read_text())
EDITOR = QML.split('id: editor',1)[1]
VERIFY = CPP.split('void verifyUnconfirmedUpdate(',1)[1].split('void sendWrite()',1)[0]
SEND = CPP.split('void sendWrite()',1)[1].split('QString m_vaultMessage;',1)[0]
class ReadbackWiring(unittest.TestCase):
    def test_only_readback_for_unknown_update(self):
        self.assertIn('if (update) verifyUnconfirmedUpdate(diagnostic)', SEND)
        self.assertIn('else endWrite(false', SEND)
        self.assertIn('api("password/show", true', VERIFY)
        self.assertNotIn('sendWrite()', VERIFY)
        self.assertNotIn('password/update', VERIFY)
        self.assertNotIn('password/create', VERIFY)
    def test_readback_fails_closed(self):
        for item in ['!ok','!ordinaryRecord(obj)','obj.value("id").toString() != m_writeId','!readTagIds(obj, currentTags)','!validWriteFields(obj)']:
            self.assertIn(item, VERIFY)
        self.assertIn('Save result could not be verified', VERIFY)
    def test_compare_intended_tags(self):
        self.assertIn('m_requestedTags = tagIds',CPP)
        self.assertIn('sameTags(currentTags, m_requestedTags)',VERIFY)
        self.assertIn('sameTags(currentTags, m_expectedTags)',VERIFY)
        self.assertIn('verification.add(actual == desired, actual == before, desired != before)', VERIFY)
        self.assertIn('m_beforeWrite.insert(key, obj.value(key))', CPP)
        for key in ['label','username','password','url','notes','favorite','folder','customFields','hidden','cseType']:
            self.assertIn('"'+key+'"',CPP.split('static QStringList verifiedFields()',1)[1].split('static bool validWriteFields',1)[0])
    def test_lock_and_cleanup(self):
        clear=CPP.split('void clearWrite()',1)[1].split('void completeWrite',1)[0]
        for item in ['m_writeBody = QJsonObject()','m_beforeWrite = QJsonObject()','m_requestedTags.clear()','m_expectedTags.clear()']:
            self.assertIn(item,clear)
        self.assertIn('if (!update) m_writeBody = QJsonObject()',SEND)
        self.assertIn('void endWrite(bool success, QString id,',CPP)
        self.assertIn('editor.clearDraft(); editor.errorMessage = ""; editor.saving = false',EDITOR)
    def test_diagnostics_no_body(self):
        helper=CPP.split('static QString apiErrorSummary',1)[1].split('static bool readTagIds',1)[0]
        self.assertIn('obj.value("status")',helper)
        self.assertIn('obj.value("id")',helper)
        self.assertIn('[0-9a-fA-F]{8}',helper)
        self.assertNotIn('obj.value("message")',helper)
        self.assertIn('qWarning().noquote() << "Passwords write not confirmed:" << diagnostic',SEND)
    def test_refresh_not_discard_after_error(self):
        fn=EDITOR[EDITOR.index('function cancelEdit()'):EDITOR.index('function refreshAfterWrite(id)',EDITOR.index('function cancelEdit()'))]
        js='''const assert=require('assert'); let saving=false,refreshing=false,navigationReady=false,dirty=true,retryBlocked=true,refreshed=0,discarded=0;
const controller={state:'connected'}, showPassword={checked:true}, pageStack={push(){discarded++}}, discardEditDialog={}, editor={}, recordId='r';
function hideKeyboard(){} function cancelConfirmed(){refreshed++}
'''+fn+'''
cancelEdit(); assert.equal(refreshed,1); assert.equal(discarded,0);
retryBlocked=false; cancelEdit(); assert.equal(discarded,1);
dirty=false; cancelEdit(); assert.equal(refreshed,2);
saving=true; cancelEdit(); assert.equal(refreshed,2);
'''
        subprocess.run(['node','-e',js],check=True)
        self.assertIn('editor.retryBlocked && !editor.operationBusy ? "Refresh" : "Cancel"',EDITOR)
if __name__ == '__main__': unittest.main()
