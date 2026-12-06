#pragma once
#include <algorithm>

namespace FnpTags {
// Generic over Qt containers or standard containers, so the exact merge
// used by the controller can also be exercised without the Sailfish SDK.
template<typename List, typename Value>
bool contains(const List &list, const Value &value) {
    return std::find(list.begin(), list.end(), value) != list.end();
}

template<typename IdList, typename Tags, typename Id>
bool preserveDeleted(const IdList &requested, const IdList &expected,
                     const Tags &deleted, const Id &record,
                     IdList &payload, IdList &preserved) {
    payload = requested;
    preserved.clear();
    for (const auto &tag : deleted) {
        // A visible tag has moved to Trash since the record was loaded.
        if (contains(requested, tag.id) || contains(expected, tag.id)) {
            payload.clear(); preserved.clear(); return false;
        }
        if (contains(tag.passwordIds, record)) {
            preserved.push_back(tag.id);
            payload.push_back(tag.id);
        }
    }
    // Nextcloud interprets [] or omitted tags as no change, not clear all.
    if (payload.empty()) payload.push_back(Id());
    return true;
}
}
