#include "../tagrelations.h"
#include <cassert>
#include <iostream>
#include <string>
#include <vector>
using Id=std::string;
using Ids=std::vector<Id>;
struct Tag { Id id; Ids passwordIds; };
int main() {
    using FnpTags::preserveDeleted;
    Id record="r";
    Ids payload, preserved;
    unsigned n=0;
    auto check=[&](Ids requested, Ids expected, std::vector<Tag> tags, bool ok, Ids want, Ids hidden) {
        assert(preserveDeleted(requested,expected,tags,record,payload,preserved)==ok);
        assert(payload==want); assert(preserved==hidden); ++n;
    };
    check({"linux","win"},{"linux","server"},{{"old",{"r"}}},true,{"linux","win","old"},{"old"});
    check({},{"linux"},{{"old",{"r"}},{"old2",{"r"}}},true,{"old","old2"},{"old","old2"});
    check({},{"linux"},{{"old",{"other"}}},true,{""},{});
    check({"win"},{"linux"},{{"old",{"other"}}},true,{"win"},{});
    check({"win"},{"linux"},{{"win",{"other"}}},false,{},{});
    check({"win"},{"linux"},{{"linux",{"r"}}},false,{},{});
    check({"win"},{"linux"},{{"old",{"r"}},{"linux",{"r"}}},false,{},{});
    check({"win"},{"linux"},{},true,{"win"},{});
    check({},{"linux"},{},true,{""},{});
    check({"win"},{"linux"},{{"old",{"r","other"}},{"unrelated",{"other"}}},true,{"win","old"},{"old"});
    std::cout << "TAG_RELATIONS_OK " << n << "/10\n";
}
