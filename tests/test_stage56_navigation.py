"""Execute actual QML JS handlers with mocked controller and stack; no Silica runtime."""
from pathlib import Path
import subprocess, unittest
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT=Path(__file__).resolve().parents[1]
QML=untranslated((ROOT/'main.qml').read_text())
DETAIL=QML.split('id: detailPage',1)[1].split('id: editPage',1)[0]
EDITOR=QML.split('id: editPage',1)[1]

def js(src):
    subprocess.run(['node','-e',src],check=True)

class Stage56(unittest.TestCase):
    def test_write_success_retains_disabled_draft(self):
        handler=EDITOR.split('onWriteCompleted: {',1)[1].split('\n                }',1)[0]
        js('''const assert=require('assert'); let count=0;
const controller={state:'connected'}, showPassword={checked:true};
const editor={saving:true,dirty:true,validDraft:true,recordId:'',retryBlocked:false,writeAccepted:false,
    refreshAfterWrite(id){assert.equal(id,'saved');assert(this.saving);assert(this.validDraft);assert(!showPassword.checked);this.retryBlocked=true;count++;},clearDraft(){throw Error('cleared early')}};
function completed(success,savedId,message){'''+handler+'''}
completed(true,'saved','ok');assert.equal(count,1);assert.equal(editor.recordId,'saved');assert(editor.validDraft && editor.writeAccepted && editor.retryBlocked && !editor.saving && !editor.dirty);
completed(true,'other','ok');assert.equal(count,1);
editor.saving=true;editor.dirty=true;editor.writeAccepted=false;completed(false,'','conflict');assert(editor.dirty && editor.retryBlocked && !editor.saving);assert.equal(editor.errorMessage,'conflict');assert.equal(count,1);
editor.saving=true;controller.state='locked';completed(true,'other','ok');assert.equal(count,1);
''')
        self.assertIn('property bool operationBusy: saving || refreshing || navigationReady',EDITOR)
        self.assertIn('visible: editor.validDraft',EDITOR)
        # The new fixed overlay is intentional; the draft remains mounted underneath.
        self.assertIn('opacity: editor.operationBusy ? 0.15 : 1',EDITOR)
        self.assertIn('visible: editor.operationBusy && controller.state',EDITOR)
        self.assertIn('if (status === PageStatus.Inactive && navigationStarted) clearDraft()',EDITOR)
        self.assertIn('!retryBlocked && controller.state === "connected"',EDITOR)
    def test_resume_hidden_until_valid_destination(self):
        handler=QML.split('id: resumeDetail;',1)[1].split('onTriggered: {',1)[1].split('\n        }',1)[0]
        js('''const assert=require('assert');let retries=0, calls=[], cancelled=0, data={row:2,recordId:'r'}, status=1;
const home={}, detailPage={}, PageStatus={Active:1}, PageStackAction={Immediate:2};
const appWindow={homePage:home,resumeReady:true,resumeRecordId:'r',detailProperties(r){return {recordId:r.recordId};},cancelResume(){cancelled++;this.resumeReady=false;this.resumeRecordId='';}};
const controller={state:'connected',vaultBusy:false,recordForId(id){assert.equal(id,'r');return data;}};
const Qt={application:{active:true}}, pageStack={busy:false,currentPage:home,push(page,props,action){assert.equal(appWindow.resumeRecordId,'r');assert(!appWindow.resumeReady);calls.push([page,props,action]);return {status};}};
function restart(){retries++;} function resume(){'''+handler+'''}
pageStack.busy=true;resume();assert.equal(retries,1);assert.equal(calls.length,0);
pageStack.busy=false;Qt.application.active=false;resume();assert.equal(calls.length,0);Qt.application.active=true;
controller.vaultBusy=true;resume();assert.equal(calls.length,0);controller.vaultBusy=false;
resume();assert.deepStrictEqual(calls,[[detailPage,{recordId:'r'},2]]);assert.equal(cancelled,1);assert(!appWindow.resumeRecordId);
appWindow.resumeReady=true;appWindow.resumeRecordId='r';status=0;resume();assert.equal(calls.length,2);assert.equal(appWindow.resumeRecordId,'r');assert(!appWindow.resumeReady);
appWindow.resumeReady=true;data=null;resume();assert.equal(calls.length,2);assert.equal(cancelled,2);
appWindow.resumeReady=true;appWindow.resumeRecordId='r';controller.state='locked';resume();assert.equal(calls.length,2);
''')
        self.assertIn('property bool restoringDetail: controller.state === "connected" && appWindow.resumeRecordId.length > 0',QML)
        self.assertIn('visible: controller.state === "connected" && !page.restoringDetail', QML)
        self.assertIn('visible: !page.restoringDetail', QML)
        self.assertIn('else if (controller.state === "connected" && appWindow.resumeRecordId === recordId && recordId.length)',DETAIL)
        self.assertIn('if (!success || controller.state !== "connected") { appWindow.cancelResume(); return }',QML)
    def test_new_from_detail_only_inherits_folder(self):
        handler=DETAIL.split('text: "New password"',1)[1].split('onClicked: {',1)[1].split('\n                        }',1)[0]
        js('''const assert=require('assert');let row={row:4,folderId:'folder',username:'secret',tagIds:['t']},calls=[],hidden=0;
const detail={recordId:'r',hidePassword(){hidden++},clearNotice(){}};
const controller={recordForId(id){assert.equal(id,'r');return row;}},Folders={rootId:'root'},editPage={},pageStack={push(page,props){calls.push(props)}};
function create(){'''+handler+'''}
create();assert.deepStrictEqual(calls,[{initialFolderId:'folder'}]);assert.equal(hidden,1);
row={row:1};create();assert.deepStrictEqual(calls[1],{initialFolderId:'root'});
row=null;create();assert.equal(calls.length,2);
''')
        self.assertIn('property string resumeOnLockId: editingExisting ? recordId : ""',EDITOR)
        self.assertIn('folderId = Folders.path(fs, initialFolderId) !== null ? initialFolderId : Folders.rootId',EDITOR)
        self.assertIn('property var tagIds: []',EDITOR)
    def test_refresh_error_keeps_form_and_no_resave(self):
        fn=EDITOR.split('function cancelConfirmed()',1)[1].split('function cancelEdit()',1)[0]
        js('''const assert=require('assert');let saving=false,refreshing=false,navigationReady=false,retryBlocked=true,recordId='r',calls=[];
const controller={state:'connected'},cancelTimer={restart(){calls.push('cancel')}};
function clearDraft(){calls.push('clear')}function refreshAfterWrite(id){calls.push(id)}
function cancelConfirmed()'''+fn+'''
cancelConfirmed();assert.deepStrictEqual(calls,['r']);retryBlocked=false;cancelConfirmed();assert.deepStrictEqual(calls,['r','clear','cancel']);saving=true;cancelConfirmed();assert.equal(calls.length,3);
''')
        self.assertIn('backNavigation: false',EDITOR)
        self.assertIn('!saving && !retryBlocked && controller.state',EDITOR)
        self.assertIn('onCancelRequested: editor.cancelEdit()',EDITOR)
        self.assertIn('enabled: editor.editingEnabled',EDITOR)

if __name__=='__main__': unittest.main()
