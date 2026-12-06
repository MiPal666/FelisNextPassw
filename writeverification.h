#ifndef FNP_WRITEVERIFICATION_H
#define FNP_WRITEVERIFICATION_H

namespace FnpWrite {
enum class Result { Requested, Unchanged, Partial, Different };
// Feed one comparison per field (the full tag set is one field).
struct Verification {
    bool allRequested = true;
    bool allBefore = true;
    bool someRequestedChange = false;
    void add(bool matchesRequested, bool matchesBefore, bool wasChanged) {
        allRequested = allRequested && matchesRequested;
        allBefore = allBefore && matchesBefore;
        someRequestedChange = someRequestedChange || (wasChanged && matchesRequested);
    }
    Result result() const {
        if (allRequested) return Result::Requested;
        if (allBefore) return Result::Unchanged;
        if (someRequestedChange) return Result::Partial;
        return Result::Different;
    }
};
}
#endif
