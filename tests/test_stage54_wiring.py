"""Current API contract checks, replacing superseded stage 0.5-4 fallback tests."""
from pathlib import Path
import re, unittest
ROOT = Path(__file__).resolve().parents[1]
CPP = (ROOT / 'main.cpp').read_text()
SAVE = CPP.split('Q_INVOKABLE QString saveRecord',1)[1].split('QString vaultMessage()',1)[0]
VERIFY = CPP.split('void verifyUnconfirmedUpdate(',1)[1].split('void sendWrite()',1)[0]
SEND = CPP.split('void sendWrite()',1)[1].split('QString m_vaultMessage;',1)[0]
class Stage55(unittest.TestCase):
    def test_exact_clear_payload(self):
        self.assertIn('if (tagIds.isEmpty()) tagArray.append(QStringLiteral(""));', SAVE)
        self.assertIn('if (!sameTags(r.tagIds, tagIds))', SAVE)
        self.assertIn('issues/836', SAVE)
        self.assertEqual(SAVE.count('tagArray.append(QStringLiteral(""))'), 1)
    def test_no_repeat_on_error_or_mismatch(self):
        self.assertNotIn('sendWrite()', VERIFY)
        self.assertNotIn('m_tagFallbackUsed', CPP)
        self.assertNotIn('allowTagClearFallback', CPP)
        self.assertIn('if (update) verifyUnconfirmedUpdate(diagnostic)', SEND)
    def test_success_only_after_readback_for_clear(self):
        self.assertIn('if (verification.result() == FnpWrite::Result::Requested)', VERIFY)
        self.assertIn('if (update && m_writeBody.contains("tags"))', SEND)
        self.assertIn('verifyUnconfirmedUpdate(QStringLiteral("HTTP 200"), true)', SEND)
        self.assertNotIn('57b4fe05', VERIFY)
    def test_version(self):
        spec = (ROOT/'rpm/harbour-felisnextpassw.spec').read_text()
        version = re.search(r'^Version:\s*(\S+)', spec, re.M).group(1)
        release = re.search(r'^Release:\s*(\S+)', spec, re.M).group(1)
        full = version + '-' + release
        self.assertIn('setApplicationVersion(QStringLiteral("' + full + '"))', CPP)
        self.assertEqual(CPP.count('FelisNextPassw/' + full), 2)
if __name__ == '__main__': unittest.main()
