"""Exercise actual QML JavaScript handlers in Node with mocked page stack/controller.
Does not test Silica animation, Qt signal ordering, or on-device rendering.
"""
from pathlib import Path
import subprocess, unittest
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT = Path(__file__).resolve().parents[1]
QML = untranslated((ROOT / 'main.qml').read_text())
CPP = (ROOT / 'main.cpp').read_text()
DETAIL = QML.split('id: detailPage',1)[1].split('id: editPage',1)[0]
EDITOR = QML.split('id: editPage',1)[1]

def js(source):
    subprocess.run(['node','-e',source],check=True)

class Navigation(unittest.TestCase):
    def test_edit_return_same_page_new_replace(self):
        handler = EDITOR.split('id: finishWriteNavigation;',1)[1].split('onTriggered: {',1)[1].split('\n                }\n            }',1)[0]
        js('''const assert=require('assert'); let calls=[], retries=0;
const oldDetail={position:120}; const detailPage={}; const editor={navigationReady:true,navigationStarted:false,returnDetail:oldDetail,recordId:'r',retryBlocked:false,errorMessage:''};
let row={row:2,recordId:'r'};
const controller={state:'connected',recordForId(id){assert.equal(id,'r');return row;}};
const Qt={application:{active:true}};
const pageStack={busy:false,currentPage:editor,pop(page){calls.push(['pop',page]);},replaceAbove(home,page,props){assert.equal(home,appWindow.homePage);calls.push(['replace',page,props]);}};
const appWindow={homePage:{},detailProperties(r){return {recordId:r.recordId,recordRow:r.row}}};
function restart(){retries++;}
function finish(){'''+handler+'''}
finish(); assert.deepStrictEqual(calls,[['pop',oldDetail]]); assert.equal(oldDetail.position,120);
finish(); assert.equal(calls.length,1);
editor.navigationReady=true; editor.navigationStarted=false; editor.returnDetail=null; finish(); assert.deepStrictEqual(calls[1],['replace',detailPage,{recordId:'r',recordRow:2}]);
editor.navigationReady=true; editor.navigationStarted=false; editor.recordId=''; finish(); assert.deepStrictEqual(calls[2],['pop',undefined]);
editor.navigationReady=true; editor.navigationStarted=false; editor.recordId='r'; row=null; finish(); assert.equal(calls.length,3); assert(editor.retryBlocked && editor.errorMessage);
editor.navigationReady=true; pageStack.busy=true; finish(); assert.equal(retries,1); assert(editor.navigationReady);
pageStack.busy=false; Qt.application.active=false; finish(); assert.equal(calls.length,3); assert(editor.navigationReady);
Qt.application.active=true; controller.state='locked'; finish(); assert.equal(calls.length,3);
''')
    def test_detail_update_and_fail_closed(self):
        fn = DETAIL.split('function refreshRecord(success)',1)[1].split('function hidePassword()',1)[0]
        js('''const assert=require('assert'); let recordId='r',recordRow=1,recordLabel='old',recordUser='old',recordUrl='old',recordNotes='old',recordTags='old',recordFolder='old',recordFavorite=false,recordCustomFields=[],refreshError='',hidden=0,cleared=0;
let data={row:4,label:'new',username:'user',url:'https://example.com',favorite:true};
const controller={state:'connected',vaultMessage:'Network error',recordForId(id){assert.equal(id,'r');return data;}};
const appWindow={detailProperties(r){return {recordRow:r.row,recordLabel:r.label,recordUser:r.username,recordUrl:r.url,recordFavorite:r.favorite,recordNotes:'notes',recordTags:'tag',recordFolder:'folder',recordCustomFields:[{label:'custom'}]}}};
function hidePassword(){hidden++} function clearNotice(){cleared++}
function refreshRecord(success)'''+fn+'''
refreshRecord(true); assert.equal(recordRow,4); assert.equal(recordLabel,'new'); assert.equal(recordNotes,'notes'); assert.equal(recordTags,'tag'); assert.equal(recordFolder,'folder'); assert(recordFavorite); assert.equal(recordCustomFields[0].label,'custom'); assert(!refreshError);
refreshRecord(false); assert.equal(recordRow,-1); assert(!recordLabel && !recordUser && !recordUrl && !recordNotes && !recordTags && !recordFolder && !recordFavorite); assert.equal(recordCustomFields.length,0); assert.equal(refreshError,'Network error'); assert.equal(recordId,'r');
refreshRecord(true); assert.equal(recordRow,4); data=null; refreshRecord(true); assert.equal(recordRow,-1); assert.equal(refreshError,'Record no longer available.'); assert.equal(hidden,4); assert.equal(cleared,4);
''')
    def test_refresh_stays_on_editor_and_failure_no_navigation(self):
        fn=EDITOR.split('function refreshAfterWrite(id)',1)[1].split('Timer {',1)[0]
        handler=EDITOR.split('onVaultLoadCompleted: {',1)[1].split('\n                }',1)[0]
        js('''const assert=require('assert'); let recordId='',refreshing=false,navigationReady=false,errorMessage='old',retryBlocked=false,refreshes=0,nav=0;
const controller={state:'connected',vaultBusy:false,vaultMessage:'offline',refresh(){refreshes++}};
const editor={get refreshing(){return refreshing},set refreshing(v){refreshing=v},get navigationReady(){return navigationReady},set navigationReady(v){navigationReady=v},set errorMessage(v){errorMessage=v}};
const finishWriteNavigation={restart(){nav++}};
function refreshAfterWrite(id)'''+fn+'''
function loaded(success){'''+handler+'''}
refreshAfterWrite('r'); assert.equal(recordId,'r'); assert(refreshing && retryBlocked); assert.equal(refreshes,1); assert.equal(nav,0);
loaded(false); assert(!refreshing && !navigationReady && errorMessage==='offline'); assert.equal(nav,0);
refreshAfterWrite('r'); loaded(true); assert(navigationReady && !refreshing); assert.equal(nav,1);
loaded(true); assert.equal(nav,1); controller.state='locked'; refreshAfterWrite('r'); assert.equal(refreshes,2);
''')
    def test_lock_resume_id(self):
        handler=QML.split('onAboutToLock: {',1)[1].split('\n        }',1)[0]
        js('''const assert=require('assert'); const home={searchQuery:'search',swipeCancelled:false,cancelParentSwipe(){this.swipeCancelled=true},finishSearchEditing(){},restoreSearch(v){this.searchQuery=v}};
const appWindow={homePage:home,resumeReady:true,resumeRecordId:''}; const resumeDetail={stop(){}}, lifecycleNavigation={stop(){}};
const pageStack={currentPage:home};
function lock(){'''+handler+'''}
lock(); assert.equal(appWindow.resumeRecordId,''); assert.equal(home.swipeCancelled,true);
pageStack.currentPage={recordId:'existing'}; lock(); assert.equal(appWindow.resumeRecordId,'existing');
pageStack.currentPage={recordId:'saved-new',resumeOnLockId:''}; lock(); assert.equal(appWindow.resumeRecordId,'');
pageStack.currentPage={recordId:'edited',resumeOnLockId:'edited'}; lock(); assert.equal(appWindow.resumeRecordId,'edited');
pageStack.currentPage=home; lock(); assert.equal(appWindow.resumeRecordId,'edited');
pageStack.currentPage={}; lock(); assert.equal(appWindow.resumeRecordId,'');
''')
    def test_draft_erased_and_no_post_lock_prompt(self):
        fn=EDITOR.split('function clearDraft()',1)[1].split('function folderLabel()',1)[0]
        js('''const assert=require('assert'); let initialized=true,validDraft=true,dirty=true,folderId='f',tagIds=['t'],folderOptions=['f'],tagOptions=['t'],revision='rev',folderOpen=true,tagsExpanded=true;
const titleEdit={text:'draft'},userEdit={text:'user'},passEdit={text:'pw'},urlEdit={text:'url'},notesEdit={text:'notes'},showPassword={checked:true},favoriteEdit={checked:true},Folders={rootId:'root'};
function hideKeyboard(){}
function clearDraft()'''+fn+'''
clearDraft(); for(const f of [titleEdit,userEdit,passEdit,urlEdit,notesEdit])assert.equal(f.text,''); assert(!dirty&&!initialized&&!validDraft&&!showPassword.checked&&!favoriteEdit.checked&&!revision&&!tagIds.length&&!folderOptions.length&&!tagOptions.length); assert.equal(folderId,'root');
''')
        self.assertIn('text: "Unsaved changes will be lost when the application locks."',EDITOR)
        self.assertNotIn('draftDiscarded',QML)
        self.assertIn('cancelTimer.stop(); finishWriteNavigation.stop()',EDITOR)
        self.assertIn('editor.clearDraft(); editor.errorMessage = ""; editor.saving = false',EDITOR)
        self.assertIn('Result unknown',CPP)
        self.assertIn('pageStack.push(discardEditDialog',EDITOR)

if __name__ == '__main__': unittest.main()
