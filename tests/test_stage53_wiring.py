"""Static source wiring checks. The Qt URL test is separate."""
from pathlib import Path
import unittest
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT = Path(__file__).resolve().parents[1]
CPP = (ROOT / 'main.cpp').read_text()
QML = untranslated((ROOT / 'main.qml').read_text()).split('id: editPage', 1)[1]
SAVE = CPP.split('Q_INVOKABLE QString saveRecord',1)[1].split('QString vaultMessage()',1)[0]
SEND = CPP.split('void sendWrite()',1)[1].split('QString m_vaultMessage;',1)[0]
VERIFY = CPP.split('void verifyUnconfirmedUpdate(',1)[1].split('void sendWrite()',1)[0]
class Stage53(unittest.TestCase):
    def test_explicit_empty_entry_only_on_change(self):
        self.assertIn('if (!sameTags(r.tagIds, tagIds)) {\n                if (tagIds.isEmpty()) tagArray.append(QStringLiteral(""));\n                body.insert("tags", tagArray);\n            }', SAVE)
        self.assertIn('QJsonArray tagArray;\n        for (const auto &tag : tagIds) tagArray.append(tag);', SAVE)
        self.assertNotIn('tagArray.append(root)', SAVE)
    def test_verify_even_confirmed_clear(self):
        self.assertIn('if (update && m_writeBody.contains("tags"))\n                    verifyUnconfirmedUpdate(QStringLiteral("HTTP 200"), true);', SEND)
        self.assertIn('if (confirmed)', VERIFY)
        self.assertIn('endWrite(true, m_writeId, "Password saved.");', VERIFY)
        self.assertIn('if (verification.result() == FnpWrite::Result::Requested)', VERIFY)
        self.assertIn('[this, diagnostic, confirmed]', VERIFY)
    def test_backend_validation_before_write(self):
        self.assertIn('return FnpWrite::validRecordUrl(url);', CPP)
        self.assertLess(SAVE.index('if (!validRecordUrl(url)) return'), SAVE.index('m_writeInProgress = true'))
    def test_form_validation_and_feedback(self):
        self.assertIn('property bool urlValid: controller.validRecordUrl(urlEdit.text)', QML)
        self.assertIn('&& urlValid', QML)
        self.assertIn('acceptEnabled: editor.canSubmit', QML)
        self.assertIn('onAcceptRequested: editor.submit()', QML)
        self.assertIn('errorHighlight: !editor.urlValid', QML)
        self.assertIn('visible: editor.initialized && !editor.urlValid; text: "Enter a valid URL"', QML)
        self.assertIn('if (!controller.validRecordUrl(urlEdit.text)) return', QML)
if __name__ == '__main__': unittest.main()
