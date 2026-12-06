#include "../recordurl.h"
#include <cassert>
#include <iostream>
int main() {
    const char *good[] = {"", "https://github.com", "http://192.168.9.1", "https://server.local:8443", "http://localhost", "http://[::1]:8080", "https://example.com/a%20b?x=1#here", "HTTPS://example.com"};
    const char *bad[] = {"github.com", "https://", "not a URL", "https://example.com/a b", "ftp://example.com", "javascript:alert(1)", "https://user:pass@example.com", "https://@example.com", "http://example.com:0", "http://example.com:65536", " https://example.com", "https://example.com\\path", "https://example.com/%zz"};
    int count = 0;
    for (const auto s : good) { assert(FnpWrite::validRecordUrl(QString::fromUtf8(s))); ++count; }
    for (const auto s : bad) { assert(!FnpWrite::validRecordUrl(QString::fromUtf8(s))); ++count; }
    assert(!FnpWrite::validRecordUrl(QStringLiteral("https://example.com/") + QString(2048, QLatin1Char('a')))); ++count;
    std::cout << "RECORD_URL_OK " << count << "/22\n";
}
