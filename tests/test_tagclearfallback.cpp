// Historical filename kept for overlay updates. The fallback is removed in 0.5-5.
#include "../writeverification.h"
#include <cassert>
#include <iostream>
int main() {
    using FnpWrite::Result;
    // Exhaustive combinations of match-to-requested and match-to-before for
    // two changed fields (tags and folder), including a no-match conflict.
    unsigned tests = 0;
    for (unsigned tags = 0; tags < 3; ++tags) {
        for (unsigned folder = 0; folder < 3; ++folder) {
            FnpWrite::Verification v;
            v.add(tags == 0, tags == 1, true);
            v.add(folder == 0, folder == 1, true);
            const auto expected = tags == 0 && folder == 0 ? Result::Requested :
                tags == 1 && folder == 1 ? Result::Unchanged :
                tags == 0 || folder == 0 ? Result::Partial : Result::Different;
            assert(v.result() == expected);
            ++tests;
        }
    }
    std::cout << "TAG_CLEAR_READBACK_OK " << tests << "/9\n";
}
