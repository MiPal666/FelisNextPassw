#include "../customfields.h"
#include <cassert>
#include <iostream>
int main() {
    using namespace FnpFields;
    int n = 0;
    auto check = [&](bool ok) { assert(ok); ++n; };
    check(displayFields("").isEmpty());
    check(displayFields("[]").isEmpty());
    check(displayFields("{}").isEmpty());
    check(displayFields("[broken").isEmpty());
    const QString raw = QString::fromUtf8(R"([
        {"label":"Duplicate","type":"text","value":"one"},
        {"label":"_internal","type":"secret","value":"hidden"},
        {"label":"Duplicate","type":"secret","value":"two"},
        {"label":"Data","type":"data","value":"internal"},
        {"label":"Email","type":"email","value":"x@example.org"},
        {"label":"URL","type":"url","value":"https://example.org"},
        {"label":"File","type":"file","value":"/test.txt"},
        {"label":"Unknown","type":"future","value":"unknown"},
        {"label":"Empty","type":"secret","value":""},
        {"label":"Malformed","type":"text","value":4},
        null,
        {"label":"Markup","type":"text","value":"<b>čau</b>"}
    ])");
    const auto fields = displayFields(raw);
    check(fields.size() == 7);
    check(fields.at(0).toMap().value("value").toString() == "one");
    check(fields.at(1).toMap().value("fieldIndex").toInt() == 2);
    check(fields.at(1).toMap().value("secret").toBool());
    check(fields.at(1).toMap().value("hasValue").toBool());
    check(fields.at(1).toMap().value("value").toString().isEmpty());
    check(fieldAt(raw, 2).value("value").toString() == "two");
    check(fieldAt(raw, 0).value("value").toString() == "one");
    check(fieldAt(raw, 1).isEmpty());
    check(fieldAt(raw, 3).isEmpty());
    check(fieldAt(raw, 7).isEmpty());
    check(fieldAt(raw, 9).isEmpty());
    check(fieldAt(raw, 10).isEmpty());
    check(fieldAt(raw, -1).isEmpty());
    check(fieldAt(raw, 12).isEmpty());
    check(fields.at(2).toMap().value("type").toString() == "email");
    check(fields.at(3).toMap().value("type").toString() == "url");
    check(fields.at(4).toMap().value("type").toString() == "file");
    check(!fields.at(5).toMap().value("hasValue").toBool());
    check(fields.at(6).toMap().value("value").toString() == QString::fromUtf8("<b>čau</b>"));
    std::cout << "CUSTOM_FIELDS_OK " << n << "/24\n";
}
