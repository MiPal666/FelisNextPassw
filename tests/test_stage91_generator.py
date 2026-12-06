"""Wiring and mocked QML JS tests; not an integration test of Sailfish Silica."""
from pathlib import Path
import subprocess, unittest
import re
def untranslated(source):
    return re.sub(r'qsTr\(("[^"\n]*")\)', r'\1', source)

ROOT=Path(__file__).resolve().parents[1]
CPP=(ROOT/'main.cpp').read_text(); QML=untranslated((ROOT/'main.qml').read_text())
GEN=QML.split('id: generatorPage',1)[1].split('id: tagManagementPage',1)[0]
EDITOR=QML.split('id: editPage',1)[1].split('id: generatorPage',1)[0]
class Generator(unittest.TestCase):
    def runjs(self, body): subprocess.run(['node','-e',body],check=True)
    def test_apply_and_open(self):
        funcs=EDITOR[EDITOR.index('function openGenerator()'):EDITOR.index('function markDirty()')]
        self.runjs('''const assert=require('assert'); let editingEnabled=true, calls=[], dirty=false; const editor={}, generatorPage={}, passEdit={text:'old'},showPassword={checked:true},Qt={application:{active:true}},pageStack={busy:false,push(...a){calls.push(a)}};function hideKeyboard(){};function markDirty(){dirty=true}; const draftRevealTimer={restart(){},stop(){}};
'''+funcs+'''
openGenerator(); assert.equal(calls.length,1); assert.equal(passEdit.text,'old'); assert(!dirty&&!showPassword.checked);
assert(applyGeneratedPassword('new'));assert.equal(passEdit.text,'new');assert(dirty&&!showPassword.checked);
editingEnabled=false; assert(!applyGeneratedPassword('other'));openGenerator();assert.equal(calls.length,1);assert.equal(passEdit.text,'new');
editingEnabled=true;Qt.application.active=false;assert(!applyGeneratedPassword('other'));openGenerator();assert.equal(calls.length,1);
''')
    def test_generator_handlers(self):
        funcs=GEN[GEN.index('function clearCandidate()'):GEN.index('Component.onCompleted:')]
        self.runjs('''const assert=require('assert'); let candidate='',usable=true,passwordLength=8,classes=15,excludeAmbiguous=true, generationFailed=false,copied=false,preferenceError=false,preferencesDirty=false,ready=true,editorPage=null,requests=[],prefs=[],copy=[],pops=0,restarts=0; const Qt={application:{active:true}},regenerateTimer={stop(){},restart(){restarts++}},copyFeedback={stop(){},restart(){}},pageStack={pop(){pops++}},controller={state:"connected",generatePassword(...a){requests.push(a);return 'abcdefgh'},saveGeneratorPreferences(...a){prefs.push(a);return true},copyDraftPassword(v){copy.push(v);return true}};
'''+funcs+'''
regenerate();assert.equal(candidate,'abcdefgh');assert.deepStrictEqual(requests[0],[8,15,true]);acceptCandidate();assert.deepStrictEqual(copy,['abcdefgh']);assert(copied);assert.equal(pops,0);
toggleClass(1);assert.equal(classes,14);assert.equal(candidate,'');assert.equal(restarts,1);assert(preferencesDirty);persistPreferences();assert(!preferencesDirty);assert.deepStrictEqual(prefs[0],[8,14,true]);acceptCandidate();assert.equal(copy.length,1);
classes=2;toggleClass(2);assert.equal(classes,2);regenerate();editorPage={applyGeneratedPassword(v){assert.equal(v,'abcdefgh');return true}};acceptCandidate();assert.equal(candidate,'');assert.equal(pops,1);
regenerate();cancelCandidate();assert.equal(candidate,'');assert.equal(pops,2);
usable=false;regenerate();assert.equal(candidate,'');acceptCandidate();cancelCandidate();assert.equal(pops,2);
''')
    def test_crypto_and_validation(self):
        f=CPP.split('Q_INVOKABLE QString generatePassword(',1)[1].split('Q_INVOKABLE bool copyDraftPassword',1)[0]
        for x in ['sodium_init() < 0','randombytes_uniform(upper)','FnpGenerator::valid(length, mask)','sodium_memzero(buffer.data(), buffer.size())','Qt::ApplicationActive','m_state != "connected"']: self.assertIn(x,f)
        self.assertNotIn('api(',f)
    def test_preferences_only(self):
        f=CPP.split('Q_INVOKABLE bool saveGeneratorPreferences(',1)[1].split('Q_INVOKABLE QString generatePassword',1)[0]
        self.assertEqual(f.count('settings.setValue('),3)
        for x in ['generator/length','generator/classes','generator/excludeAmbiguous']: self.assertIn(x,f)
        self.assertNotIn('candidate',f)
    def test_lock_and_copy(self):
        self.assertIn('onAboutToLock: generator.clearCandidate()',GEN)
        self.assertIn('if (!Qt.application.active) generator.clearCandidate()',GEN)
        self.assertIn('else { persistPreferences(); clearCandidate() }',GEN)
        self.assertIn('candidate = ""',GEN)
        self.assertIn('property string resumeOnLockId: editorPage ? editorPage.resumeOnLockId : ""',GEN)
        f=CPP.split('Q_INVOKABLE bool copyDraftPassword(',1)[1].split('Q_INVOKABLE bool canEditRecord',1)[0]
        self.assertIn('copyValue(value)',f);self.assertIn('Qt::ApplicationActive',f)
        self.assertIn('QTimer::singleShot(30000',CPP)
        self.assertIn('clearCopied();\n        lockVault();',CPP)
        self.assertIn('clearRecords();',CPP)
    def test_ui(self):
        self.assertIn('pageStack.push(generatorPage)',QML)
        self.assertIn('pageStack.push(generatorPage, {editorPage: editor})',EDITOR)
        self.assertIn('onClicked: editor.openGenerator()',EDITOR)
        self.assertIn('onCancelRequested: generator.cancelCandidate()',GEN)
        self.assertIn('persistPreferences(); clearCandidate(); pageStack.pop()',GEN)
        self.assertIn('!lengthSlider.down',GEN)
        self.assertIn('acceptText: "Use password"',GEN)
        self.assertIn('minimumValue: 8; maximumValue: 128; stepSize: 1',GEN)
        self.assertIn('automaticCheck: false',GEN)
        self.assertNotIn('saveRecord(',GEN)
if __name__=='__main__':unittest.main()
