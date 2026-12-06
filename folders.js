// Pure helpers: folder membership uses IDs, never labels.
var rootId = "00000000-0000-0000-0000-000000000000"
function lookup(folders, id) {
    for (var i = 0; i < folders.length; ++i)
        if (folders[i].id === id) return folders[i]
    return null
}
function path(folders, id) {
    if (id === rootId) return "Root folder"
    var seen = [], parts = []
    while (id !== rootId) {
        if (!id || seen.indexOf(id) !== -1) return null
        seen.push(id)
        var f = lookup(folders, id)
        if (!f) return null
        parts.unshift(f.label)
        id = f.parentId
    }
    return parts.join(" / ")
}
function children(folders, id) {
    var result = []
    for (var i = 0; i < folders.length; ++i) {
        var f = folders[i]
        if (f.parentId === id && f.id !== rootId && path(folders, f.id) !== null) result.push(f)
    }
    return result
}
// A folder search includes its descendants; browsing without a query is direct only.
function inSubtree(folders, id, ancestor) {
    if (id === ancestor) return true
    var seen = []
    while (id && id !== rootId && seen.indexOf(id) === -1) {
        seen.push(id)
        var f = lookup(folders, id)
        if (!f) return false
        id = f.parentId
        if (id === ancestor) return true
    }
    return false
}
function containsTag(ids, id) {
    if (!ids) return false
    for (var i = 0; i < ids.length; ++i) if (ids[i] === id) return true
    return false
}
function filtered(records, query, favoritesOnly, descending, folderId, folders, tagId, trashOnly, trashFolders) {
    var q = query.trim().toLowerCase(), result = []
    folders = folders || []
    trashFolders = trashFolders || []
    for (var i = 0; i < records.length; ++i) {
        var r = records[i]
        if (!!(r.trashed || r.inheritedTrash) !== !!trashOnly) continue
        if (trashOnly) {
            if (!trashMember(trashFolders, r.folderId, folderId, q)) continue
            if (!q || (r.label + " " + r.username + " " + r.url).toLowerCase().indexOf(q) >= 0) result.push(r)
            continue
        }
        if (tagId && !containsTag(r.tagIds, tagId)) continue
        if (!tagId && !favoritesOnly && folderId && r.folderId !== folderId &&
            (!q || !inSubtree(folders, r.folderId, folderId))) continue
        if (!tagId && favoritesOnly && !r.favorite) continue
        if (!q || (r.label + " " + r.username + " " + r.url).toLowerCase().indexOf(q) >= 0) result.push(r)
    }
    if (descending) result.reverse()
    return result
}
// Expanded IDs are UI state only. The label selects direct contents; the arrow toggles children.
function scopes(folders, expanded) {
    expanded = expanded || []
    var roots = children(folders, rootId)
    var result = [
        {id:"", favorite:false, label:"All passwords", depth:0, branch:false, expanded:false},
        {id:"", favorite:true, label:"★  Favorites", depth:0, branch:false, expanded:false},
        {id:rootId, favorite:false, label:"Folders", depth:0, branch:roots.length > 0, expanded:expanded.indexOf(rootId) !== -1}
    ]
    if (expanded.indexOf(rootId) === -1) return result
    var seen = [rootId], stack = []
    for (var i = roots.length - 1; i >= 0; --i) stack.push({folder:roots[i], depth:1})
    while (stack.length) {
        var entry = stack.pop(), f = entry.folder
        if (seen.indexOf(f.id) !== -1) continue
        seen.push(f.id)
        var nested = children(folders, f.id), open = expanded.indexOf(f.id) !== -1
        result.push({id:f.id, favorite:false, label:f.label, depth:entry.depth, branch:nested.length > 0, expanded:open})
        if (open) for (var j = nested.length - 1; j >= 0; --j) stack.push({folder:nested[j], depth:entry.depth + 1})
    }
    return result
}
function toggleBranch(expanded, id) {
    var next = expanded.slice(), index = next.indexOf(id)
    if (index === -1) next.push(id)
    else next.splice(index, 1)
    return next
}
function revealSelection(folders, expanded, id) {
    var next = expanded.slice(), seen = []
    if (!id || id === rootId || path(folders, id) === null) return next
    while (id !== rootId && seen.indexOf(id) === -1) {
        seen.push(id)
        var f = lookup(folders, id)
        if (!f) break
        id = f.parentId
        if (next.indexOf(id) === -1) next.push(id)
    }
    return next
}

// Add tag scopes after the folder tree; identifiers are never mixed with folder IDs.
function tagLookup(tags, id) { return lookup(tags, id) }
function allScopes(folders, expanded, tags, tagsOpen, includeTrash) {
    var result = scopes(folders, expanded)
    result.push({id:"", tagId:"", tagHeader:true, favorite:false, label:"Tags", depth:0, branch:tags.length > 0, expanded:tagsOpen})
    if (tagsOpen) for (var i = 0; i < tags.length; ++i)
        result.push({id:"", tagId:tags[i].id, color:tags[i].color, favorite:false, label:tags[i].label, depth:1, branch:false, expanded:false})
    if (includeTrash) result.push({id:"", trash:true, favorite:false, label:"Trash", depth:0, branch:false, expanded:false})
    return result
}
function isSelected(entry, folderId, favorite, tagId, trashOnly) {
    if (trashOnly || entry.trash) return !!trashOnly && !!entry.trash
    if (entry.tagHeader) return false
    if (entry.tagId) return entry.tagId === tagId
    return !tagId && entry.favorite === favorite && entry.id === folderId
}

// Collapse the top level, preserving nested branch preferences for reopening.
function collapseRoot(expanded) {
    var next = expanded.slice(), index = next.indexOf(rootId)
    if (index !== -1) next.splice(index, 1)
    return next
}
// Inclusive indexes for the expanded branch or selected row.
function scopeRevealRange(entries, kind, id, folderId, favorite, tagId, trashOnly) {
    if (!kind) return null
    for (var i = 0; i < entries.length; ++i) {
        var e = entries[i]
        var match = kind === "selected" ? isSelected(e, folderId, favorite, tagId, trashOnly) :
                    kind === "tags" ? e.tagHeader === true :
                    kind === "folder" && !e.tagHeader && !e.tagId && !e.trash && e.id === id && !e.favorite
        if (!match) continue
        var end = i
        if (kind !== "selected")
            while (end + 1 < entries.length && entries[end + 1].depth > e.depth) ++end
        return {first:i, last:end}
    }
    return null
}
// Uniform rows. Minimal movement if a branch fits; align its header if it is taller
// than the viewport, so the first children are visible and the rest can be scrolled.
function scopeScrollTarget(offset, viewport, rowHeight, count, range) {
    var limit = Math.max(0, count * rowHeight - viewport)
    var top = Math.max(0, Math.min(offset, limit))
    if (!range || viewport <= 0 || rowHeight <= 0) return top
    var first = range.first * rowHeight, bottom = (range.last + 1) * rowHeight
    if (bottom - first > viewport) top = first
    else if (first < top) top = first
    else if (bottom > top + viewport) top = bottom - viewport
    return Math.max(0, Math.min(top, limit))
}

// Folder rows are only shown in a folder scope or the trash. Keep All/Favorites/Tags password-only.
function folderRows(folders, trashFolders, folderId, trashOnly, query, descending) {
    var result = [], q = query.trim().toLowerCase()
    var source = trashOnly ? trashFolders.filter(function(f) { return trashMember(trashFolders, f.parentId, folderId, q) }) : (folderId ? children(folders, folderId) : [])
    for (var i = 0; i < source.length; ++i) {
        var f = source[i]
        if (!q || f.label.toLowerCase().indexOf(q) >= 0) result.push(f)
    }
    if (descending) result.reverse()
    return result
}
function parentChoices(folders, id) {
    var out = [{id:rootId,label:"Root folder"}]
    for (var i = 0; i < folders.length; ++i) {
        var f = folders[i], p = path(folders, f.id)
        if (p !== null && (!id || !inSubtree(folders, f.id, id))) out.push({id:f.id,label:p})
    }
    var rest = out.slice(1)
    rest.sort(function(a,b) { return a.label.toLowerCase().localeCompare(b.label.toLowerCase()) })
    return [out[0]].concat(rest)
}
// With no search, show direct children only, and independently deleted objects
// whose parent is outside the visible trash tree at its root. Search includes descendants.
function trashMember(trashFolders, parentId, currentId, query) {
    if (!currentId) return !!query || !lookup(trashFolders, parentId)
    return parentId === currentId || (!!query && inSubtree(trashFolders, parentId, currentId))
}
// Breadcrumb follows the visible trash hierarchy, not the original live ancestors.
function trashPath(folders, id) {
    var parts = [], seen = []
    while (id) {
        if (seen.indexOf(id) !== -1) return null
        var f = lookup(folders, id)
        if (!f) break
        seen.push(id); parts.unshift(f.label); id = f.parentId
    }
    return parts.length ? parts.join(" / ") : null
}
function parentScope(folders, trashFolders, folderId, trashOnly) {
    if (!folderId || folderId === rootId) return null
    var f = lookup(trashOnly ? trashFolders : folders, folderId)
    if (!f) return null
    if (trashOnly) return lookup(trashFolders, f.parentId) ? f.parentId : ""
    return path(folders, f.parentId) !== null ? f.parentId : rootId
}
function parentSwipe(dx, dy, threshold) {
    return dx >= threshold && dx > 1.5 * Math.abs(dy)
}
function visibleContents(folders, records, id) {
    var f = 0, r = 0
    for (var i = 0; i < folders.length; ++i)
        if (folders[i].id !== id && inSubtree(folders, folders[i].id, id)) ++f
    for (var j = 0; j < records.length; ++j)
        if (inSubtree(folders, records[j].folderId, id)) ++r
    return {folders:f,records:r}
}

function validTagColor(color) { return typeof color === "string" && /^#[0-9a-fA-F]{6}$/.test(color) && color.length === 7 }
function trashTagRows(tags, folderId, trashOnly, query, descending) {
    if (!trashOnly || folderId) return []
    var q = query.trim().toLowerCase(), result = []
    for (var i = 0; i < tags.length; ++i)
        if (tags[i].trashed && (!q || tags[i].label.toLowerCase().indexOf(q) >= 0)) result.push(tags[i])
    if (descending) result.reverse()
    return result
}

// A deleted tag is a relationship view, not a deleted password container.
// Reuse existing record rows; do not duplicate or reclassify their lifecycle state.
function trashTagRecords(records, tags, id, query, descending) {
    var tag = tagLookup(tags, id), out = [], q = query.trim().toLowerCase()
    if (!tag || !tag.trashed) return out
    for (var i = 0; i < records.length; ++i) {
        var r = records[i]
        if (!containsTag(tag.passwordIds, r.recordId)) continue
        if (!q || (r.label + " " + r.username + " " + r.url).toLowerCase().indexOf(q) >= 0) out.push(r)
    }
    if (descending) out.reverse()
    return out
}

// A separate sorted, folder-only tree for record/parent selection. The existing
// scope tree and all of its navigation behavior remain unchanged.
function pickerRows(folders, allowed, expanded) {
    var permitted = [], i
    for (i=0;i<folders.length;i++) if (lookup(allowed, folders[i].id)) permitted.push(folders[i])
    permitted.sort(function(a,b) { return a.label.toLowerCase().localeCompare(b.label.toLowerCase()) })
    var out = scopes(permitted, expanded).slice(2)
    if (!lookup(allowed, rootId)) return []
    out[0].label = "Root folder"
    return out
}
function tagItems(tags, ids) {
    var out = []
    if (!ids) return out
    for (var i=0;i<ids.length;i++) {
        var tag = lookup(tags, ids[i])
        if (tag) out.push({id:tag.id, label:tag.label, color:tag.color})
    }
    return out
}

// contentX increases when the finger moves LEFT (forward/accept in Sailfish).
function dialogSwipe(dx, dy, threshold) {
    if (!isFinite(dx) || !isFinite(dy) || !isFinite(threshold) || threshold <= 0) return 0
    if (Math.abs(dx) < threshold || Math.abs(dx) < Math.abs(dy) * 1.6) return 0
    return dx > 0 ? 1 : -1
}
