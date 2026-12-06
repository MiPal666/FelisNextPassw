#include "../writeverification.h"
#include <cassert>
#include <iostream>
using FnpWrite::Result;
using FnpWrite::Verification;
int main() {
    int tests = 0;
    auto expect = [&](Verification v, Result result) { assert(v.result() == result); ++tests; };
    // All tags removed and other fields unchanged.
    { Verification v; v.add(true,false,true); v.add(true,true,false); expect(v,Result::Requested); }
    // Tags and moved folder both match.
    { Verification v; v.add(true,false,true); v.add(true,false,true); expect(v,Result::Requested); }
    // No mutation is visible.
    { Verification v; v.add(false,true,true); v.add(true,true,false); expect(v,Result::Unchanged); }
    // Folder saved, tag removal did not happen.
    { Verification v; v.add(false,true,true); v.add(true,false,true); expect(v,Result::Partial); }
    // Tags removed but changed custom field does not match preserved value.
    { Verification v; v.add(true,false,true); v.add(false,false,false); expect(v,Result::Partial); }
    // Third-party state differs from both, no requested change verified.
    { Verification v; v.add(false,false,true); v.add(true,true,false); expect(v,Result::Different); }
    // A no-op is verified, not attributed to this write.
    { Verification v; v.add(true,true,false); expect(v,Result::Requested); }
    // An unchanged field matching desired is not a partial success.
    { Verification v; v.add(false,false,true); v.add(true,true,false); v.add(false,true,true); expect(v,Result::Different); }
    // Some intended values present, unrelated concurrent change also present.
    { Verification v; v.add(true,false,true); v.add(false,false,true); expect(v,Result::Partial); }
    std::cout << "WRITE_VERIFICATION_OK " << tests << "/9\n";
}
