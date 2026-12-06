"""Static source wiring and actual QML JS handlers, not a Qt/Silica runtime."""
from pathlib import Path
import unittest, subprocess
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT = Path(__file__).resolve().parents[1]
CPP = (ROOT/'main.cpp').read_text()
QML = untranslated((ROOT/'main.qml').read_text())
DETAIL = QML.split('id: detailPage',1)[1].split('id: editPage',1)[0]
HEADER = (ROOT/'customfields.h').read_text()
class CustomFields(unittest.TestCase):
    def test_secret_values_not_in_model(self):
        self.assertIn('{"value", secret ? QString() : value}', HEADER)
        self.assertIn('if (label.startsWith', HEADER)
        self.assertNotIn('type == "data"', HEADER)
        self.assertIn('error.error == QJsonParseError::NoError && doc.isArray()', HEADER)
        self.assertIn('index < 0 || index >= array.size()', HEADER)
    def test_backend_guard_and_clipboard(self):
        for name in ['copyCustomField','revealCustomField']:
            fn=CPP.split(name+'(',1)[1].split('\n    }',1)[0]
            self.assertIn('Qt::ApplicationActive',fn)
            self.assertIn('recordForId(id)',fn)
            self.assertIn('if (record.isEmpty())',fn)
            self.assertIn('FnpFields::fieldAt',fn)
        self.assertIn('copyValue(value)',CPP.split('copyCustomField(',1)[1].split('\n    }',1)[0])
        self.assertIn('== "secret"',CPP.split('revealCustomField(',1)[1].split('\n    }',1)[0])
    def test_existing_write_preserves_raw_json(self):
        self.assertIn('body.insert("customFields", r.customFields)', CPP)
        self.assertIn('body.insert("customFields", QStringLiteral("[]"))', CPP)
        self.assertIn('r.customFields.fill(QChar(0)); r.customFields.clear()', CPP)
        self.assertNotIn('copyCustomField', QML.split('id: editPage',1)[1])
    def test_detail_lifecycle(self):
        self.assertIn('recordCustomFields: controller.customFieldsForRecord(r.recordId)', QML)
        self.assertIn('recordCustomFields = values.recordCustomFields', DETAIL)
        self.assertIn('onAboutToLock: { detail.hidePassword(); detail.clearNotice(); detail.recordCustomFields = []; detail.recordTagItems = [] }', DETAIL)
        self.assertIn('detail.recordCustomFields = []',DETAIL.split('onChanged: if',1)[1])
        self.assertIn('onTriggered: detail.hidePassword()',DETAIL)
        self.assertIn('onActiveChanged: if (!Qt.application.active) { detail.hidePassword(); detail.clearNotice() }',DETAIL)
    def test_copy_and_reveal_handlers(self):
        functions=DETAIL[DETAIL.index('function hidePassword()'):DETAIL.index('onStatusChanged:')]
        # Property declarations sit between the actual JS functions; remove only those.
        functions='\n'.join(l for l in functions.splitlines() if not l.strip().startswith('property '))
        code='''const assert=require('assert');
let revealed=false,revealedPassword='',revealedCustomIndex=-1,revealedCustomValue='',actionsEnabled=true,recordId='r',noticeField='',noticeError='',hideRunning=false,copiedCalls=[],revealCalls=[];
const hideTimer={stop(){hideRunning=false},restart(){hideRunning=true}};
const noticeTimer={stop(){},restart(){}};
const controller={copyCustomField(id,i){assert.equal(id,'r');copiedCalls.push(i);return i!==9;},revealCustomField(id,i){assert.equal(id,'r');revealCalls.push(i);return i===9?'':'secret'+i;},passwordForRecord(){return 'main';}};
'''+functions+'''
copyCustom(2);assert(copied('custom:2'));assert.equal(revealedCustomValue,'');assert.deepStrictEqual(copiedCalls,[2]);
copyCustom(9);assert.equal(errorFor('custom:9'),'Nothing to copy');
toggleCustom(2);assert.equal(revealedCustomValue,'secret2');assert.equal(revealedCustomIndex,2);assert(hideRunning);
toggleCustom(4);assert.equal(revealedCustomValue,'secret4');assert.equal(revealedCustomIndex,4);
toggleCustom(4);assert(!revealedCustomValue && revealedCustomIndex===-1 && !hideRunning);
toggleCustom(2);togglePassword();assert(revealed && revealedPassword==='main' && !revealedCustomValue && hideRunning);
toggleCustom(2);assert(!revealed && !revealedPassword && revealedCustomValue==='secret2');
hidePassword();assert(!revealedCustomValue && revealedCustomIndex===-1 && !hideRunning);
toggleCustom(9);assert(!revealedCustomValue && !hideRunning);assert.equal(errorFor('custom:9'),'No value available');
actionsEnabled=false;let n=revealCalls.length;toggleCustom(2);copyCustom(4);assert.equal(revealCalls.length,n);assert.deepStrictEqual(copiedCalls,[2,9]);
'''
        subprocess.run(['node','-e',code],check=True)
    def test_rendered_plain_text_and_separate_eye(self):
        section=DETAIL.split('text: "Custom fields"',1)[1]
        self.assertIn('textFormat: Text.PlainText',section)
        self.assertIn('onClicked: detail.copyCustom(customRow.fieldIndex)',section)
        self.assertIn('onClicked: detail.toggleCustom(customRow.fieldIndex)',section)
        self.assertIn('customRow.secretField ? Theme.itemSizeSmall : 0',section)
        self.assertIn('opacity: detail.copied(customRow.feedbackKey) ? 1 : 0',section)
        self.assertNotIn('openUrl(',section)
if __name__=='__main__': unittest.main()
