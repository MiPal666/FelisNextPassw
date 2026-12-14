import QtQuick 2.0
import Sailfish.Silica 1.0
import QtMultimedia 5.0
import "folders.js" as Folders

ApplicationWindow {
    id: appWindow
    // Do not initialise the audio backend until an actual copy sound is requested.
    property var copyPlayer: null
    Component {
        id: copyPlayerComponent
        MediaPlayer {
            source: "file:///usr/share/sounds/jolla-ambient/stereo/keyboard_letter.wav"
        }
    }
    Connections {
        target: controller
        onCopySoundRequested: {
            if (controller.soundEnabled && Qt.application.active) {
                if (!appWindow.copyPlayer)
                    appWindow.copyPlayer = copyPlayerComponent.createObject(appWindow)
                if (appWindow.copyPlayer) {
                    appWindow.copyPlayer.stop()
                    appWindow.copyPlayer.play()
                }
            }
        }
        onSoundEnabledChanged: {
            if (!controller.soundEnabled && appWindow.copyPlayer) {
                appWindow.copyPlayer.stop()
                appWindow.copyPlayer.destroy()
                appWindow.copyPlayer = null
            }
        }
    }
    property var homePage: null
    // Navigation state survives a lock in memory only, never on disk.
    property string resumeSearch: ""
    property string resumeRecordId: ""
    property bool resumeReady: false
    property bool lifecycleBusy: false
    property bool lifecycleReturn: false
    property string lifecycleError: ""
    // Only public, non-vault pages opened from the entry screen may remain above a locked home.
    function lockedPageNeedsReturn() {
        var current = pageStack.currentPage
        return controller.state === "locked" && appWindow.homePage && current &&
               current !== appWindow.homePage && current.allowedWhileLocked !== true
    }
    function openTagEditor(id) {
        if (lifecycleBusy || !controller.canWrite) return
        var t = id ? controller.tagForId(id) : null
        if (id && (!t || !controller.canManageTag(id, "edit"))) return
        if (homePage) { homePage.finishSearchEditing(); homePage.scopeOpen = false }
        pageStack.push(tagEditor, {tagId:id || "", revision:t ? t.revision : "", initialLabel:t ? t.label : "", initialColor:t ? t.color : "#3498db"})
    }
    function confirmTag(id, operation) {
        if (lifecycleBusy || !controller.canManageTag(id, operation)) return
        var t = controller.tagForId(id)
        if (!t || !t.revision) return
        if (homePage) { homePage.finishSearchEditing(); homePage.scopeOpen = false }
        pageStack.push(tagLifecycleDialog, {tagId:id, revision:t.revision, tagLabel:t.label, operation:operation})
    }
    function runTagLifecycle(id, revision, operation) {
        lifecycleBusy = true
        lifecycleError = controller.changeTagState(id, revision, operation)
        if (lifecycleError.length) lifecycleBusy = false
    }
    function openFolderEditor(id, parentId) {
        if (lifecycleBusy || !controller.canWrite) return
        var f = id ? controller.folderForId(id) : null
        if (id && (!f || !controller.canManageFolder(id, "edit"))) return
        if (homePage) { homePage.finishSearchEditing(); homePage.scopeOpen = false }
        pageStack.push(folderEditor, {folderId:id || "", revision:f ? f.revision : "", initialLabel:f ? f.label : "", initialParent:f ? f.parentId : (parentId || Folders.rootId)})
    }
    function confirmFolder(id, operation) {
        if (lifecycleBusy || !controller.canManageFolder(id, operation)) return
        var f = controller.folderForId(id)
        if (!f || !f.revision) return
        var count = Folders.visibleContents(controller.folders.concat(controller.trashFolders), controller.records, id)
        if (homePage) { homePage.finishSearchEditing(); homePage.scopeOpen = false }
        pageStack.push(folderLifecycleDialog, {folderId:id, revision:f.revision, folderLabel:f.label, operation:operation, visibleFolders:count.folders, visibleRecords:count.records})
    }
    function runFolderLifecycle(id, revision, operation) {
        lifecycleBusy = true
        lifecycleError = controller.changeFolderState(id, revision, operation)
        if (lifecycleError.length) lifecycleBusy = false
    }
    function confirmLifecycle(id, operation) {
        if (lifecycleBusy || controller.state !== "connected" || controller.vaultBusy || !controller.canManageRecord(id, operation)) return
        var r = controller.recordForId(id)
        if (!r || !r.revision) return
        lifecycleError = ""
        if (homePage) homePage.finishSearchEditing()
        pageStack.push(lifecycleDialog, {recordId:id, revision:r.revision, recordLabel:r.label, operation:operation, resumeOnLockId: pageStack.currentPage === homePage ? "" : id})
    }
    function runLifecycle(id, revision, operation) {
        lifecycleBusy = true
        lifecycleError = controller.changeRecordState(id, revision, operation)
        if (lifecycleError.length) lifecycleBusy = false
    }
    Timer {
        id: lifecycleNavigation; interval: 50; repeat: false
        onTriggered: {
            if (!appWindow.lifecycleReturn || controller.state !== "connected") return
            if (pageStack.busy || !Qt.application.active) { restart(); return }
            appWindow.lifecycleReturn = false
            appWindow.lifecycleBusy = false
            if (pageStack.currentPage && pageStack.currentPage !== appWindow.homePage && !pageStack.currentPage.tagManagement) pageStack.pop(appWindow.homePage)
        }
    }
    function detailProperties(r) {
        return {recordId: r.recordId || "", recordRow: r.row, recordLabel: r.label, recordUser: r.username, recordUrl: r.url, recordFavorite: r.favorite, recordTrashed: !!(r.trashed || r.inheritedTrash), recordInheritedTrash: !!r.inheritedTrash, recordNotes: controller.notesAt(r.row), recordCustomFields: controller.customFieldsForRecord(r.recordId), recordTags: controller.tagsAt(r.row), recordTagItems: Folders.tagItems(controller.tags.concat(controller.trashTags), r.tagIds), recordFolder: r.folderId === Folders.rootId ? qsTr("Root folder") : (Folders.path(controller.folders.concat(controller.trashFolders), r.folderId) || qsTr("Unavailable folder"))}
    }
    function cancelResume() {
        resumeRecordId = ""; resumeReady = false; resumeDetail.stop()
    }
    function openRecord(r) {
        if (lifecycleBusy || controller.state !== "connected" || controller.vaultBusy || !r || r.row === undefined || r.row < 0) return
        cancelResume()
        if (homePage) homePage.finishSearchEditing()
        pageStack.push(detailPage, detailProperties(r))
    }
    Timer {
        id: resumeDetail; interval: 50; repeat: false
        onTriggered: {
            if (!appWindow.resumeReady || !appWindow.resumeRecordId || controller.state !== "connected" || controller.vaultBusy || !Qt.application.active) return
            if (pageStack.busy) { restart(); return }
            if (pageStack.currentPage !== appWindow.homePage) { appWindow.cancelResume(); return }
            var r = controller.recordForId(appWindow.resumeRecordId)
            if (!r || r.row === undefined || r.row < 0) { appWindow.cancelResume(); return }
            // Keep the home list covered until the restored detail is active.
            appWindow.resumeReady = false
            var restored = pageStack.push(detailPage, appWindow.detailProperties(r), PageStackAction.Immediate)
            if (restored && restored.status === PageStatus.Active) appWindow.cancelResume()
        }
    }
    Connections {
        target: Qt.application
        onActiveChanged: if (Qt.application.active && appWindow.resumeReady) resumeDetail.restart()
    }
    Connections {
        target: controller
        onAboutToLock: {
            resumeDetail.stop(); appWindow.resumeReady = false
            lifecycleNavigation.stop(); appWindow.lifecycleBusy = false; appWindow.lifecycleReturn = false; appWindow.lifecycleError = ""
            if (appWindow.homePage) {
                appWindow.homePage.cancelParentSwipe()
                appWindow.homePage.finishSearchEditing()
                appWindow.homePage.scopeOpen = false
                appWindow.homePage.expandedFolders = []
                appWindow.homePage.tagsOpen = false
                appWindow.homePage.vaultError = false
                if (!appWindow.homePage.restoringDetail || appWindow.homePage.searchQuery)
                    appWindow.resumeSearch = appWindow.homePage.searchQuery
                appWindow.homePage.restoreSearch("")
            }
            var current = pageStack.currentPage
            // Re-lock during restoration must not lose the pending destination.
            if (current !== appWindow.homePage || !appWindow.resumeRecordId) {
                appWindow.resumeRecordId = current && current.resumeOnLockId !== undefined ? current.resumeOnLockId :
                    (current && current !== appWindow.homePage && current.recordId !== undefined ? current.recordId : "")
            }
        }
        onLifecycleCompleted: {
            if (controller.state !== "connected" || !appWindow.lifecycleBusy) return
            appWindow.lifecycleError = "" // backend warning is shown in both detail and list
            appWindow.lifecycleReturn = success
            controller.refresh()
        }
        onVaultLoadCompleted: {
            if (appWindow.lifecycleBusy) {
                if (appWindow.lifecycleReturn) lifecycleNavigation.restart()
                else appWindow.lifecycleBusy = false
            }
            if (controller.state === "connected" && appWindow.homePage) {
                appWindow.homePage.vaultError = !success
                if (success) appWindow.homePage.validateFolder()
                if (appWindow.resumeSearch) {
                    appWindow.homePage.restoreSearch(appWindow.resumeSearch)
                    appWindow.resumeSearch = ""
                }
            }
            if (!appWindow.resumeRecordId) return
            if (!success || controller.state !== "connected") { appWindow.cancelResume(); return }
            appWindow.resumeReady = true
            resumeDetail.restart()
        }
        onChanged: {
            if (controller.state !== "locked" && controller.state !== "connected") {
                appWindow.cancelResume(); appWindow.resumeSearch = ""
                if (appWindow.homePage) appWindow.homePage.resetNavigation()
            }
            if (appWindow.lockedPageNeedsReturn()) {
                Qt.inputMethod.hide()
                returnHome.restart()
            }
        }
    }
    Timer {
        id: returnHome; interval: 50; repeat: false
        onTriggered: {
            if (!appWindow.lockedPageNeedsReturn()) return
            if (pageStack.busy) restart()
            else pageStack.pop(appWindow.homePage, PageStackAction.Immediate)
        }
    }
    cover: Component {
        CoverBackground {
            id: vaultCover
            // Match FelisAuth: no account data, app name or cover actions.
            Column {
                anchors.centerIn: parent
                width: parent.width
                spacing: Theme.paddingMedium
                Image {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width * 0.84, vaultCover.height * 0.62)
                    height: width
                    source: "file:///usr/share/harbour-felisnextpassw/icons/harbour-felisnextpassw.png"
                    fillMode: Image.PreserveAspectFit
                    smooth: true
                }
                Label {
                    width: parent.width
                    text: controller.state === "connected" ? qsTr("Unlocked") : qsTr("Locked")
                    horizontalAlignment: Text.AlignHCenter
                    color: Theme.secondaryColor
                    font.pixelSize: Theme.fontSizeSmall
                }
            }
        }
    }
    initialPage: Component {
        Page {
            id: page
            Component.onCompleted: appWindow.homePage = page
            property bool entryScreen: ["signedOut", "locked", "pinSetup"].indexOf(controller.state) >= 0
            onEntryScreenChanged: if (entryScreen) pinFocus.restart()
            Timer { id: pinFocus; interval: 180; repeat: false; onTriggered: if (page.status === PageStatus.Active && Qt.application.active && (controller.state === "locked" || controller.state === "pinSetup") && !controller.pinWaiting && list.headerItem) list.headerItem.focusPin() }
            property string searchQuery: ""
            property bool favoritesOnly: false
            property bool trashOnly: false
            property string folderId: ""
            property string tagId: ""
            property bool tagsOpen: false
            property bool scopeOpen: false
            property var expandedFolders: []
            property bool vaultError: false
            property bool restoringDetail: controller.state === "connected" && appWindow.resumeRecordId.length > 0
            property real scopeScrollOffset: 0
            property string scopeRevealKind: ""
            property string scopeRevealId: ""
            function scheduleScopeScroll(kind, id, offset) {
                scopeScrollAnimation.stop()
                scopeScrollOffset = offset
                scopeRevealKind = kind
                scopeRevealId = id
                restoreScopeScroll.restart()
            }
            function toggleScopeBranch(id) {
                var offset = scopeList.contentY - scopeList.originY
                var opening = expandedFolders.indexOf(id) === -1
                if (opening) tagsOpen = false
                expandedFolders = Folders.toggleBranch(expandedFolders, id)
                scheduleScopeScroll(opening ? "folder" : "", id, offset)
            }
            Timer {
                id: restoreScopeScroll; interval: 1; repeat: false
                onTriggered: if (page.scopeOpen) {
                    // The model is replaced on a tree toggle. Recalculate against the new rows.
                    scopeList.forceLayout()
                    var entries = scopeList.model
                    var range = Folders.scopeRevealRange(entries, page.scopeRevealKind, page.scopeRevealId,
                                                        page.folderId, page.favoritesOnly, page.tagId, page.trashOnly)
                    var target = Folders.scopeScrollTarget(page.scopeScrollOffset, scopeList.height,
                                                           Theme.itemSizeSmall, entries.length, range)
                    var start = Folders.scopeScrollTarget(page.scopeScrollOffset, scopeList.height,
                                                          Theme.itemSizeSmall, entries.length, null)
                    scopeList.contentY = scopeList.originY + start
                    if ((page.scopeRevealKind === "folder" || page.scopeRevealKind === "tags") && Math.abs(start - target) > 1) {
                        scopeScrollAnimation.from = scopeList.contentY
                        scopeScrollAnimation.to = scopeList.originY + target
                        scopeScrollAnimation.start()
                    } else scopeList.contentY = scopeList.originY + target
                }
            }
            NumberAnimation {
                id: scopeScrollAnimation
                target: scopeList
                property: "contentY"
                duration: 160
                easing.type: Easing.OutCubic
            }
            onScopeOpenChanged: if (!scopeOpen) { restoreScopeScroll.stop(); scopeScrollAnimation.stop() }
            function restoreSearch(value) { search.text = value; page.searchQuery = value }
            function validateFolder() {
                if (tagId && !Folders.tagLookup(trashOnly ? controller.trashTags : controller.tags, tagId)) tagId = ""
                if (folderId && (trashOnly ? !Folders.lookup(controller.trashFolders, folderId) : Folders.path(controller.folders, folderId) === null)) folderId = ""
                var valid = []
                for (var i = 0; i < expandedFolders.length; ++i)
                    if (Folders.path(controller.folders, expandedFolders[i]) !== null) valid.push(expandedFolders[i])
                expandedFolders = valid
            }
            function resetNavigation() { scopeOpen = false; expandedFolders = []; vaultError = false; folderId = ""; tagId = ""; tagsOpen = false; favoritesOnly = false; trashOnly = false; restoreSearch("") }
            function selectFolder(id, favorite) {
                if (controller.state !== "connected" || controller.vaultBusy) return
                scopeOpen = false; trashOnly = false; tagId = ""; folderId = favorite ? "" : id; favoritesOnly = favorite; list.positionViewAtBeginning()
            }
            function selectTag(id) {
                if (controller.state !== "connected" || controller.vaultBusy) return
                scopeOpen = false; trashOnly = false; folderId = ""; favoritesOnly = false; tagId = id; list.positionViewAtBeginning()
            }
            function selectTrash(id) {
                if (controller.state !== "connected" || controller.vaultBusy) return
                scopeOpen = false; folderId = id || ""; tagId = ""; favoritesOnly = false; trashOnly = true; list.positionViewAtBeginning()
            }
            function selectTrashTag(id) {
                if (controller.state !== "connected" || controller.vaultBusy || !Folders.tagLookup(controller.trashTags, id)) return
                scopeOpen = false; folderId = ""; tagId = id; favoritesOnly = false; trashOnly = true; list.positionViewAtBeginning()
            }
            property bool inTrashTag: trashOnly && !!tagId
            property bool canGoParent: controller.state === "connected" && !controller.vaultBusy && !appWindow.lifecycleBusy && !scopeOpen && (inTrashTag || (!!folderId && folderId !== Folders.rootId && !tagId && !favoritesOnly))
            function cancelParentSwipe() {
                parentGesture.stop(); parentGesture.navigate = false; parentGesture.sourceFolder = ""
                list.swipeTracking = false; list.cancelFlick(); list.contentX = list.originX
            }
            function goParent() {
                if (!canGoParent) return
                if (inTrashTag) { finishSearchEditing(); restoreSearch(""); selectTrash(""); return }
                var parentId = Folders.parentScope(controller.folders, controller.trashFolders, folderId, trashOnly)
                if (parentId === null) return
                finishSearchEditing(); restoreSearch("")
                if (trashOnly) selectTrash(parentId)
                else selectFolder(parentId, false)
            }
            function toggleTags() {
                var offset = scopeList.contentY - scopeList.originY
                var opening = !tagsOpen
                if (opening) expandedFolders = Folders.collapseRoot(expandedFolders)
                tagsOpen = opening
                scheduleScopeScroll(opening ? "tags" : "", "", offset)
            }
            function scopeLabel() {
                if (trashOnly) {
                    var tt = Folders.tagLookup(controller.trashTags, tagId)
                    if (tt) return qsTr("Trash / ") + tt.label
                    var tf = Folders.lookup(controller.trashFolders, folderId)
                    return tf ? qsTr("Trash / ") + (Folders.trashPath(controller.trashFolders, folderId) || tf.label) : qsTr("Trash")
                }
                if (tagId) {
                    var tag = Folders.tagLookup(controller.tags, tagId)
                    return tag ? qsTr("Tags / ") + tag.label : qsTr("Selected tag")
                }
                if (folderId === Folders.rootId && !favoritesOnly) return qsTr("Folders")
                return favoritesOnly ? qsTr("Favorites") : (folderId ? (Folders.path(controller.folders, folderId) || qsTr("Selected folder")) : qsTr("All passwords"))
            }
            function finishSearchEditing() {
                if (search.focus || search.activeFocus) {
                    Qt.inputMethod.commit()
                    search.focus = false
                    Qt.inputMethod.hide()
                }
            }
            function openPublicPage(component) {
                pinFocus.stop()
                finishSearchEditing()
                if (list.headerItem) list.headerItem.clearEntryFocus()
                Qt.inputMethod.hide()
                pageStack.push(component)
            }
            onStatusChanged: {
                if (status === PageStatus.Active && controller.state === "initial") startTimer.start()
                else if (status === PageStatus.Active && page.entryScreen) pinFocus.restart()
                else if (status === PageStatus.Deactivating) { page.finishSearchEditing(); page.scopeOpen = false }
            }
            Connections {
                target: controller
                onVaultChanged: if (controller.vaultBusy) { page.scopeOpen = false; page.vaultError = false }
            }
            Timer { id: startTimer; interval: 300; repeat: false; onTriggered: controller.startup() }
            // Keep the search editor outside the list's changing header/model.
            Column {
                id: fixedHeader
                visible: controller.state === "connected" && !page.restoringDetail
                height: visible ? implicitHeight : 0
                width: parent.width
                PageHeader { visible: !page.entryScreen; title: "FelisNextPassw" }
                SearchField {
                    id: search; width: parent.width
                    visible: controller.state === "connected"
                    placeholderText: page.trashOnly || page.folderId ? qsTr("Search passwords and folders") : qsTr("Search passwords"); enabled: !controller.vaultBusy
                    onTextChanged: page.searchQuery = text
                    onActiveFocusChanged: if (activeFocus) page.scopeOpen = false
                    EnterKey.iconSource: "image://theme/icon-m-enter-close"
                    EnterKey.onClicked: page.finishSearchEditing()
                    onVisibleChanged: if (!visible) page.finishSearchEditing()
                }
                BackgroundItem {
                    width: parent.width
                    height: visible ? Theme.itemSizeSmall : 0
                    visible: controller.state === "connected"
                    enabled: !controller.vaultBusy
                    Label {
                        anchors { left: currentScopeIcon.right; right: folderArrow.left; verticalCenter: parent.verticalCenter; leftMargin: Theme.paddingMedium; rightMargin: Theme.paddingMedium }
                        text: page.scopeLabel(); textFormat: Text.PlainText; truncationMode: TruncationMode.Fade; font.bold: true
                        color: Theme.highlightColor
                    }
                    ScopeIcon { id: currentScopeIcon; anchors.left: parent.left; anchors.leftMargin: Theme.horizontalPageMargin; anchors.verticalCenter: parent.verticalCenter; width: Theme.iconSizeSmall; height: width; kind: page.trashOnly ? "trash" : page.tagId ? "tag" : page.favoritesOnly ? "star" : page.folderId ? "folder" : "list"; ink: Theme.highlightColor }
                    Label {
                        id: folderArrow
                        anchors {
                            right: parent.right
                            rightMargin: Theme.horizontalPageMargin
                            verticalCenter: parent.verticalCenter
                        }
                        text: page.scopeOpen ? "▴" : "▾"
                        color: Theme.highlightColor
                    }
                    onClicked: {
                        page.finishSearchEditing()
                        page.scopeOpen = !page.scopeOpen
                        if (page.scopeOpen) {
                            if (page.tagId && !page.trashOnly) {
                                page.expandedFolders = Folders.collapseRoot(page.expandedFolders)
                                page.tagsOpen = true
                            } else if (!page.trashOnly && page.folderId && page.folderId !== Folders.rootId) {
                                page.expandedFolders = Folders.revealSelection(controller.folders, page.expandedFolders, page.folderId)
                                page.tagsOpen = false
                            }
                            page.scheduleScopeScroll("selected", "", 0)
                        }
                    }
                }
                Rectangle {
                    id: scopePanel
                    width: parent.width
                    property real maximumMenuHeight: Math.floor(page.height * 0.42)
                    property real hintHeight: Theme.paddingLarge * 2
                    property bool overflow: scopeList.count * Theme.itemSizeSmall > maximumMenuHeight
                    height: visible ? scopeList.height + (overflow ? hintHeight : 0) : 0
                    visible: page.scopeOpen && controller.state === "connected" && !controller.vaultBusy
                    color: "transparent"
                    // Only the background is tinted; text retains normal theme contrast.
                    Rectangle { anchors.fill: parent; color: Theme.primaryColor; opacity: 0.09 }
                    SilicaListView {
                        id: scopeList
                        width: parent.width
                        height: Math.max(0, Math.min(count * Theme.itemSizeSmall,
                                        scopePanel.maximumMenuHeight - (scopePanel.overflow ? scopePanel.hintHeight : 0)))
                        clip: true
                        onMovementStarted: { restoreScopeScroll.stop(); scopeScrollAnimation.stop() }
                        model: parent.visible ? Folders.allScopes(controller.folders, page.expandedFolders, controller.tags, page.tagsOpen, true) : []
                        delegate: Item {
                            id: scopeRow
                            width: scopeList.width
                            height: Theme.itemSizeSmall
                            property var entry: modelData
                            property bool selected: Folders.isSelected(entry, page.folderId, page.favoritesOnly, page.tagId, page.trashOnly)
                            Rectangle {
                                anchors { top: parent.top; left: parent.left; right: parent.right; leftMargin: Theme.horizontalPageMargin; rightMargin: Theme.horizontalPageMargin }
                                height: 1
                                color: Theme.primaryColor
                                opacity: 0.25
                                visible: scopeRow.entry.id === Folders.rootId || scopeRow.entry.tagHeader === true || scopeRow.entry.trash === true
                            }
                            BackgroundItem {
                                id: selectScope
                                anchors { left: parent.left; right: expandScope.left; top: parent.top; bottom: parent.bottom }
                                Label {
                                    anchors {
                                        left: parent.left
                                        right: selectedMark.left
                                        verticalCenter: parent.verticalCenter
                                        leftMargin: Theme.horizontalPageMargin + Math.min(scopeRow.entry.depth, 6) * Theme.paddingLarge + (scopeRow.entry.tagId ? Theme.paddingLarge + Theme.paddingSmall : 0)
                                        rightMargin: Theme.paddingSmall
                                    }
                                    text: scopeRow.entry.depth === 0 ? controller.scopeCaption(scopeRow.entry.label) : scopeRow.entry.label
                                    font.bold: scopeRow.entry.id === Folders.rootId || scopeRow.entry.tagHeader === true || scopeRow.selected
                                    textFormat: Text.PlainText
                                    truncationMode: TruncationMode.Fade
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: scopeRow.selected || selectScope.highlighted ? Theme.highlightColor : Theme.primaryColor
                                }
                                Rectangle {
                                    visible: !!scopeRow.entry.tagId
                                    x: Theme.horizontalPageMargin + Math.min(scopeRow.entry.depth, 6) * Theme.paddingLarge
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.paddingLarge; height: width; radius: width/2
                                    color: Folders.validTagColor(scopeRow.entry.color) ? scopeRow.entry.color : Theme.secondaryColor
                                    border.color: Theme.secondaryColor; border.width: 1
                                }
                                Label {
                                    id: selectedMark
                                    anchors { right: parent.right; rightMargin: Theme.paddingMedium; verticalCenter: parent.verticalCenter }
                                    text: scopeRow.selected ? "✓" : ""
                                    color: Theme.highlightColor
                                }
                                onClicked: {
                                    if (scopeRow.entry.trash) page.selectTrash()
                                    else if (scopeRow.entry.tagHeader) page.toggleTags()
                                    else if (scopeRow.entry.tagId) page.selectTag(scopeRow.entry.tagId)
                                    else page.selectFolder(scopeRow.entry.id, scopeRow.entry.favorite)
                                }
                            }
                            BackgroundItem {
                                id: expandScope
                                anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                                width: scopeRow.entry.branch ? Theme.itemSizeSmall : 0
                                visible: scopeRow.entry.branch
                                Label {
                                    anchors.centerIn: parent
                                    text: scopeRow.entry.expanded ? "▾" : "▸"
                                    font.pixelSize: Theme.fontSizeLarge
                                    color: Theme.highlightColor
                                }
                                onClicked: { if (scopeRow.entry.tagHeader) page.toggleTags(); else page.toggleScopeBranch(scopeRow.entry.id) }
                            }
                        }
                        VerticalScrollDecorator {}
                    }
                    // Persistent scroll affordance, outside the clipped rows (no obscured choices).
                    Row {
                        anchors { top: scopeList.bottom; left: parent.left; right: parent.right }
                        height: scopePanel.overflow ? scopePanel.hintHeight : 0
                        visible: scopePanel.overflow
                        BackgroundItem {
                            width: parent.width / 2
                            height: parent.height
                            enabled: !scopeList.atYBeginning
                            Label {
                                anchors.centerIn: parent
                                text: qsTr("▲  More above")
                                font.pixelSize: Theme.fontSizeExtraSmall
                                color: Theme.highlightColor
                                opacity: parent.enabled ? 1 : 0
                            }
                            onClicked: {
                                restoreScopeScroll.stop()
                                scopeScrollAnimation.stop()
                                scopeList.contentY = Math.max(scopeList.originY, scopeList.contentY - scopeList.height)
                            }
                        }
                        BackgroundItem {
                            width: parent.width / 2
                            height: parent.height
                            enabled: !scopeList.atYEnd
                            Label {
                                anchors.centerIn: parent
                                text: qsTr("More below  ▼")
                                font.pixelSize: Theme.fontSizeExtraSmall
                                color: Theme.highlightColor
                                opacity: parent.enabled ? 1 : 0
                            }
                            onClicked: {
                                restoreScopeScroll.stop()
                                scopeScrollAnimation.stop()
                                scopeList.contentY = Math.min(scopeList.originY + Math.max(0, scopeList.contentHeight - scopeList.height), scopeList.contentY + scopeList.height)
                            }
                        }
                    }
                }
                Rectangle {
                    x: Theme.horizontalPageMargin
                    width: parent.width - 2*x
                    height: visible ? Math.max(2, Theme.paddingSmall / 3) : 0
                    visible: controller.state === "connected"
                    color: Theme.highlightColor
                    opacity: 0.65
                }
            }
            SilicaListView {
                id: list
                visible: !page.restoringDetail
                anchors { top: fixedHeader.bottom; bottom: parent.bottom; left: parent.left; right: parent.right }
                clip: true
                flickableDirection: page.canGoParent ? Flickable.HorizontalAndVerticalFlick : Flickable.VerticalFlick
                contentWidth: width + (page.canGoParent ? 2 * Theme.itemSizeSmall : 0)
                boundsBehavior: Flickable.DragAndOvershootBounds
                property real swipeStartX: 0
                property real swipeStartY: 0
                property real swipeDistance: 0
                property real swipeVertical: 0
                property bool swipeTracking: false
                onDraggingChanged: {
                    if (dragging) {
                        parentGesture.stop()
                        swipeTracking = page.canGoParent
                        swipeStartX = originX; swipeStartY = contentY
                        swipeDistance = Math.max(0, originX - contentX); swipeVertical = 0
                    } else if (swipeTracking) {
                        swipeTracking = false
                        if (Math.abs(contentX - originX) > 2 || swipeDistance > 2) {
                            parentGesture.navigate = page.canGoParent && Folders.parentSwipe(swipeDistance, swipeVertical, Theme.itemSizeSmall * 0.4)
                            parentGesture.sourceFolder = page.folderId
                            parentGesture.sourceTag = page.tagId
                            parentGesture.sourceTrash = page.trashOnly
                            parentGesture.restart()
                        }
                    }
                }
                onContentXChanged: if (swipeTracking && dragging) swipeDistance = Math.max(swipeDistance, swipeStartX - contentX)
                onContentYChanged: if (swipeTracking && dragging) swipeVertical = Math.max(swipeVertical, Math.abs(contentY - swipeStartY))
                onMovementEnded: if (!dragging && Math.abs(contentX - originX) > 1) contentX = originX
                Timer {
                    id: parentGesture; interval: 1; repeat: false
                    property bool navigate: false
                    property string sourceFolder: ""
                    property string sourceTag: ""
                    property bool sourceTrash: false
                    onTriggered: {
                        list.cancelFlick(); list.contentX = list.originX
                        if (navigate && page.canGoParent && page.status === PageStatus.Active && Qt.application.active && page.folderId === sourceFolder && page.trashOnly === sourceTrash && page.tagId === sourceTag) page.goParent()
                        navigate = false; sourceFolder = ""
                    }
                }
                model: controller.state === "connected" && !controller.vaultBusy ? (page.inTrashTag ? Folders.trashTagRecords(controller.records, controller.trashTags, page.tagId, page.searchQuery, controller.descending) : Folders.folderRows(controller.folders, controller.trashFolders, page.folderId, page.trashOnly, page.searchQuery, controller.descending).concat(Folders.trashTagRows(controller.trashTags, page.folderId, page.trashOnly, page.searchQuery, controller.descending)).concat(Folders.filtered(controller.records, page.searchQuery, page.favoritesOnly, controller.descending, page.folderId, controller.folders, page.tagId, page.trashOnly, controller.trashFolders))) : []
                PullDownMenu {
                    onActiveChanged: if (active) { page.finishSearchEditing(); page.scopeOpen = false }
                    visible: controller.state === "connected" || page.entryScreen
                    MenuItem { text: qsTr("About"); onClicked: page.openPublicPage(aboutPage) }
                    MenuItem { text: qsTr("Revoke and sign out"); visible: controller.state === "connected"; enabled: !controller.vaultBusy; onClicked: { page.finishSearchEditing(); pageStack.push(signOutDialog) } }
                    MenuItem { text: qsTr("Settings"); visible: controller.state === "connected"; enabled: !controller.vaultBusy; onClicked: { page.finishSearchEditing(); pageStack.push(lockSettingsPage) } }
                    MenuItem { text: qsTr("Lock now"); visible: controller.state === "connected"; enabled: true; onClicked: { page.finishSearchEditing(); controller.lockNow() } }
                    MenuItem { text: qsTr("Manage tags"); visible: controller.state === "connected" && !page.trashOnly; enabled: !controller.vaultBusy && !appWindow.lifecycleBusy; onClicked: { page.finishSearchEditing(); page.scopeOpen = false; pageStack.push(tagManagementPage) } }
                    MenuItem { text: qsTr("Delete tag"); visible: controller.state === "connected" && !page.trashOnly && !!page.tagId; enabled: controller.canManageTag(page.tagId, "trash") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmTag(page.tagId, "trash") }
                    MenuItem { text: qsTr("Edit tag"); visible: controller.state === "connected" && !page.trashOnly && !!page.tagId; enabled: controller.canManageTag(page.tagId, "edit") && !appWindow.lifecycleBusy; onClicked: appWindow.openTagEditor(page.tagId) }
                    MenuItem { text: qsTr("New tag"); visible: controller.state === "connected" && !page.trashOnly; enabled: controller.canWrite && !appWindow.lifecycleBusy; onClicked: appWindow.openTagEditor("") }
                    MenuItem { text: qsTr("Delete folder"); visible: controller.state === "connected" && !page.trashOnly && !!page.folderId && page.folderId !== Folders.rootId; enabled: controller.canManageFolder(page.folderId, "trash") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmFolder(page.folderId, "trash") }
                    MenuItem { text: qsTr("Edit folder"); visible: controller.state === "connected" && !page.trashOnly && !!page.folderId && page.folderId !== Folders.rootId; enabled: controller.canManageFolder(page.folderId, "edit") && !appWindow.lifecycleBusy; onClicked: appWindow.openFolderEditor(page.folderId, "") }
                    MenuItem { text: qsTr("New folder"); visible: controller.state === "connected" && !page.trashOnly; enabled: controller.canWrite && !appWindow.lifecycleBusy; onClicked: appWindow.openFolderEditor("", page.folderId || Folders.rootId) }
                    MenuItem { text: qsTr("Delete folder permanently"); visible: controller.state === "connected" && page.trashOnly && !!page.folderId && controller.canManageFolder(page.folderId, "purge"); enabled: !appWindow.lifecycleBusy; onClicked: appWindow.confirmFolder(page.folderId, "purge") }
                    MenuItem { text: qsTr("Restore folder"); visible: controller.state === "connected" && page.trashOnly && !!page.folderId && controller.canManageFolder(page.folderId, "restore"); enabled: !appWindow.lifecycleBusy; onClicked: appWindow.confirmFolder(page.folderId, "restore") }
                    MenuItem { text: qsTr("Delete tag permanently"); visible: controller.state === "connected" && page.inTrashTag; enabled: controller.canManageTag(page.tagId, "purge") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmTag(page.tagId, "purge") }
                    MenuItem { text: qsTr("Restore tag"); visible: controller.state === "connected" && page.inTrashTag; enabled: controller.canManageTag(page.tagId, "restore") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmTag(page.tagId, "restore") }
                    MenuItem { text: qsTr("Password generator"); visible: controller.state === "connected"; enabled: !controller.vaultBusy && !appWindow.lifecycleBusy; onClicked: { page.finishSearchEditing(); page.scopeOpen = false; pageStack.push(generatorPage) } }
                    MenuItem { text: controller.descending ? qsTr("Sort A–Z") : qsTr("Sort Z–A"); visible: controller.state === "connected"; enabled: !controller.vaultBusy; onClicked: { page.finishSearchEditing(); controller.descending = !controller.descending; list.positionViewAtBeginning() } }
                    MenuItem { text: qsTr("Refresh"); visible: controller.state === "connected"; enabled: !controller.vaultBusy; onClicked: { page.finishSearchEditing(); controller.refresh() } }
                    MenuItem { text: page.inTrashTag ? qsTr("Back to trash") : qsTr("Parent folder"); visible: controller.state === "connected" && page.canGoParent; onClicked: page.goParent() }
                    MenuItem { text: qsTr("New password"); visible: controller.state === "connected" && !page.trashOnly; enabled: controller.canWrite && !appWindow.lifecycleBusy; onClicked: {
                        page.finishSearchEditing()
                        pageStack.push(editPage)
                    } }
                    MenuItem { text: qsTr("Revoke and sign out"); visible: controller.state === "pinSetup"; enabled: !controller.pinWaiting; onClicked: page.openPublicPage(signOutDialog) }
                    MenuItem { text: qsTr("Forgot PIN"); visible: controller.state === "locked"; enabled: !controller.pinWaiting; onClicked: page.openPublicPage(resetPinDialog) }

                }
                header: Column {
                    width: list.width
                    spacing: Theme.paddingMedium
                    // ListView.header is a Component: its internal IDs belong to the header instance.
                    Connections {
                        target: controller
                        onClearPinEntry: {
                            if (pinForm.visible) {
                                pinFocus.stop()
                                pinInput.focus = false
                                confirmPin.focus = false
                                pinInput.text = ""
                                confirmPin.text = ""
                                Qt.inputMethod.hide()
                            }
                        }
                    }

                    function focusPin() { pinInput.forceActiveFocus() }
                    function clearEntryFocus() {
                        pinInput.text = ""; confirmPin.text = ""
                        pinInput.focus = false; confirmPin.focus = false; address.focus = false
                    }
                    Item { width: parent.width; height: controller.state !== "connected" ? Math.max(0, (list.height - entryContent.height - Theme.paddingLarge)/2) : 0 }
                    Column {
                    id: entryContent; width: parent.width; spacing: Theme.paddingMedium
                    Image { anchors.horizontalCenter: parent.horizontalCenter; visible: controller.state !== "connected"; width: Theme.itemSizeLarge; height: width; source: "file:///usr/share/harbour-felisnextpassw/icons/harbour-felisnextpassw.png"; fillMode: Image.PreserveAspectFit }
                    Label { visible: controller.state !== "connected"; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: "FelisNextPassw"; font.pixelSize: Theme.fontSizeLarge; color: Theme.highlightColor }
                    // Preserve the entry layout without displaying the version here (see About).
                    Label { visible: controller.state === "locked" || controller.state === "pinSetup"; width: parent.width; horizontalAlignment: Text.AlignHCenter; text: " "; color: Theme.secondaryColor; font.pixelSize: Theme.fontSizeExtraSmall }
                    TextField {
                        id: address; width: parent.width; visible: controller.state === "signedOut"
                        label: qsTr("Nextcloud URL"); placeholderText: "https://..."
                        inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoAutoUppercase
                        EnterKey.enabled: text.trim().length > 0
                        EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                        EnterKey.onClicked: { focus = false; Qt.inputMethod.hide(); controller.login(text) }
                    }
                    Button {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: controller.state === "signedOut"; text: qsTr("Connect")
                        enabled: address.text.trim().length > 0; onClicked: controller.login(address.text)
                    }
                    Column {
                        id: pinForm
                        width: parent.width
                        visible: controller.state === "pinSetup" || controller.state === "locked"
                        spacing: Theme.paddingSmall
                        function submitPin() {
                            if (pinInput.text.length !== 6 || controller.pinWaiting) return
                            if (controller.state === "pinSetup" && (confirmPin.text.length !== 6 || confirmPin.text !== pinInput.text)) return
                            var entered = pinInput.text
                            var repeated = confirmPin.text
                            pinInput.text = ""; confirmPin.text = ""
                            pinInput.focus = false; confirmPin.focus = false; Qt.inputMethod.hide()
                            if (controller.state === "pinSetup") controller.setupPin(entered, repeated)
                            else if (controller.state === "locked") controller.unlockPin(entered)
                        }
                        onVisibleChanged: if (!visible) { pinInput.text = ""; confirmPin.text = "" }
                        TextField {
                            id: pinInput; width: Math.min(parent.width, Theme.itemSizeLarge * 3); anchors.horizontalCenter: parent.horizontalCenter; horizontalAlignment: TextInput.AlignHCenter
                            label: controller.state === "pinSetup" ? qsTr("New PIN") : "PIN"
                            placeholderText: qsTr("Six digits")
                            echoMode: TextInput.Password
                            inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                            maximumLength: 6
                            validator: RegExpValidator { regExp: /[0-9]{0,6}/ }
                            enabled: !controller.pinWaiting
                            EnterKey.enabled: text.length === 6 && !controller.pinWaiting
                            EnterKey.iconSource: controller.state === "pinSetup" ? "image://theme/icon-m-enter-next" : "image://theme/icon-m-enter-accept"
                            EnterKey.onClicked: {
                                if (controller.state === "pinSetup") confirmPin.focus = true
                                else pinForm.submitPin()
                            }
                        }
                        TextField {
                            id: confirmPin; width: pinInput.width; anchors.horizontalCenter: parent.horizontalCenter; horizontalAlignment: TextInput.AlignHCenter
                            visible: controller.state === "pinSetup"
                            label: qsTr("Repeat PIN"); placeholderText: qsTr("Six digits")
                            echoMode: TextInput.Password
                            inputMethodHints: Qt.ImhDigitsOnly | Qt.ImhSensitiveData | Qt.ImhNoPredictiveText
                            maximumLength: 6
                            validator: RegExpValidator { regExp: /[0-9]{0,6}/ }
                            EnterKey.enabled: text.length === 6 && text === pinInput.text && !controller.pinWaiting
                            EnterKey.iconSource: "image://theme/icon-m-enter-accept"
                            EnterKey.onClicked: pinForm.submitPin()
                        }
                        Button {
                            anchors.horizontalCenter: parent.horizontalCenter
                            visible: controller.state === "pinSetup"; text: qsTr("Save PIN")
                            enabled: pinInput.text.length === 6 && !controller.pinWaiting && confirmPin.text === pinInput.text
                            onClicked: pinForm.submitPin()
                        }
                        Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: controller.state === "pinSetup" && confirmPin.text.length === 6 && confirmPin.text !== pinInput.text; text: qsTr("PINs do not match."); color: Theme.highlightColor; wrapMode: Text.Wrap }
                    }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: controller.state !== "connected"; wrapMode: Text.Wrap; textFormat: Text.PlainText; text: controller.state !== "connected" ? controller.displayMessage(controller.message) : ""; horizontalAlignment: Text.AlignHCenter }
                    }
                    BusyIndicator {
                        anchors.horizontalCenter: parent.horizontalCenter
                        running: controller.state === "working" || controller.state === "polling" || controller.vaultBusy; visible: running
                        size: BusyIndicatorSize.Medium
                    }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; visible: controller.state === "readError"; text: qsTr("Retry secure storage"); onClicked: controller.startup() }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; visible: controller.state === "storeError"; text: qsTr("Retry save"); onClicked: controller.retryStore() }
                    Button {
                        anchors.horizontalCenter: parent.horizontalCenter
                        visible: ["storeError", "revokeError"].indexOf(controller.state) >= 0
                        text: qsTr("Revoke and sign out"); enabled: !controller.vaultBusy; onClicked: { page.finishSearchEditing(); pageStack.push(signOutDialog) }
                    }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; visible: controller.state === "deleteError"; text: qsTr("Retry local removal"); onClicked: controller.retryDelete() }
                    Label {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        visible: controller.state === "connected" && controller.writeWarning.length > 0
                        text: visible ? controller.displayMessage(controller.writeWarning) : ""; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.highlightColor
                    }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; visible: controller.state === "connected" && (controller.writeWarning.length > 0 || appWindow.lifecycleError.length > 0); text: qsTr("Dismiss"); onClicked: { appWindow.lifecycleError = ""; controller.dismissWriteWarning() } }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: controller.state === "connected" && appWindow.lifecycleError.length > 0; text: controller.displayMessage(appWindow.lifecycleError); wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.highlightColor }
                    Label {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        visible: controller.state === "connected" && page.vaultError && !controller.vaultBusy; wrapMode: Text.Wrap
                        text: visible ? controller.displayMessage(controller.vaultMessage) : ""; color: Theme.secondaryColor; font.pixelSize: Theme.fontSizeSmall
                    }
                    Label {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        visible: controller.state === "connected" && !controller.vaultBusy && !page.vaultError && list.count === 0
                        text: page.trashOnly && !page.folderId && !page.tagId && !page.searchQuery.trim() ? qsTr("Trash is empty") : (!page.searchQuery.trim() && page.tagId ? qsTr("No passwords with this tag") : (page.folderId && !page.searchQuery.trim() ? qsTr("This folder is empty") : qsTr("No matching records"))); color: Theme.secondaryColor
                    }
                }
                delegate: ListItem {
                    id: recordItem
                    width: list.width; contentHeight: Math.max(Theme.itemSizeMedium, rowContent.height + 2 * Theme.paddingMedium)
                    menu: modelData.inheritedTrash || page.inTrashTag ? null : recordContext
                    Component { id: recordContext; ContextMenu {
                        MenuItem { text: qsTr("Restore"); visible: !!modelData.isTag; enabled: !!modelData.isTag && controller.canManageTag(modelData.id, "restore") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmTag(modelData.id, "restore") }
                        MenuItem { text: qsTr("Delete permanently"); visible: !!modelData.isTag; enabled: !!modelData.isTag && controller.canManageTag(modelData.id, "purge") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmTag(modelData.id, "purge") }
                        MenuItem { text: qsTr("New subfolder"); visible: !!modelData.isFolder && !modelData.trashed; enabled: controller.canWrite && !appWindow.lifecycleBusy; onClicked: appWindow.openFolderEditor("", modelData.id) }
                        MenuItem { text: qsTr("Edit"); visible: !!modelData.isFolder && !modelData.trashed; enabled: !!modelData.isFolder && controller.canManageFolder(modelData.id, "edit") && !appWindow.lifecycleBusy; onClicked: appWindow.openFolderEditor(modelData.id, "") }
                        MenuItem { text: qsTr("Delete"); visible: !!modelData.isFolder && !modelData.trashed; enabled: !!modelData.isFolder && controller.canManageFolder(modelData.id, "trash") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmFolder(modelData.id, "trash") }
                        MenuItem { text: qsTr("Restore"); visible: !!modelData.isFolder && !!modelData.trashed; enabled: !!modelData.isFolder && controller.canManageFolder(modelData.id, "restore") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmFolder(modelData.id, "restore") }
                        MenuItem { text: qsTr("Delete permanently"); visible: !!modelData.isFolder && !!modelData.trashed; enabled: !!modelData.isFolder && controller.canManageFolder(modelData.id, "purge") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmFolder(modelData.id, "purge") }
                        MenuItem { text: qsTr("Edit"); visible: !modelData.isFolder && !modelData.isTag && !modelData.trashed; enabled: !modelData.isFolder && !modelData.isTag && !appWindow.lifecycleBusy && controller.canWrite && controller.canEditRecord(modelData.recordId); onClicked: {
                            page.finishSearchEditing(); page.scopeOpen = false
                            pageStack.push(editPage, {recordId: modelData.recordId})
                        } }
                        MenuItem { text: qsTr("Delete"); visible: !modelData.isFolder && !modelData.isTag && !modelData.trashed; enabled: !modelData.isFolder && !modelData.isTag && !appWindow.lifecycleBusy && controller.canWrite && controller.canManageRecord(modelData.recordId, "trash"); onClicked: appWindow.confirmLifecycle(modelData.recordId, "trash") }
                        MenuItem { text: qsTr("Restore"); visible: !modelData.isFolder && !modelData.isTag && !!modelData.trashed; enabled: !modelData.isFolder && !modelData.isTag && !appWindow.lifecycleBusy && controller.canWrite && controller.canManageRecord(modelData.recordId, "restore"); onClicked: appWindow.confirmLifecycle(modelData.recordId, "restore") }
                        MenuItem { text: qsTr("Delete permanently"); visible: !modelData.isFolder && !modelData.isTag && !!modelData.trashed; enabled: !modelData.isFolder && !modelData.isTag && !appWindow.lifecycleBusy && controller.canWrite && controller.canManageRecord(modelData.recordId, "purge"); onClicked: appWindow.confirmLifecycle(modelData.recordId, "purge") }
                    } }
                    Column {
                        id: rowContent
                        y: (recordItem.contentHeight - height) / 2
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        Label { width: parent.width; text: (modelData.isFolder ? "▸  " : modelData.isTag ? "●  " : modelData.favorite ? "★  " : "") + modelData.label; textFormat: Text.PlainText; font.pixelSize: Theme.fontSizeMedium; font.bold: true; truncationMode: TruncationMode.Fade }
                        Label { width: parent.width; text: modelData.isTag ? qsTr("Tag · in trash") : modelData.isFolder ? (modelData.inheritedTrash ? qsTr("Folder · in deleted parent") : qsTr("Folder")) : modelData.username; textFormat: Text.PlainText; color: Theme.secondaryColor; font.pixelSize: Theme.fontSizeSmall; truncationMode: TruncationMode.Fade }
                        Label { width: parent.width; visible: !modelData.isFolder && !modelData.isTag && !!modelData.url; text: modelData.isFolder || modelData.isTag ? "" : modelData.url; textFormat: Text.PlainText; color: Theme.secondaryColor; font.pixelSize: Theme.fontSizeSmall; truncationMode: TruncationMode.Fade }
                        Label { width: parent.width; visible: !modelData.isFolder && !modelData.isTag && page.searchQuery.trim().length > 0; text: visible ? (Folders.path(controller.folders.concat(controller.trashFolders), modelData.folderId) || qsTr("Unavailable folder")) : ""; textFormat: Text.PlainText; color: Theme.highlightColor; font.pixelSize: Theme.fontSizeSmall; truncationMode: TruncationMode.Fade }
                    }
                    Rectangle {
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.horizontalPageMargin; rightMargin: Theme.horizontalPageMargin }
                        height: 1
                        color: Theme.primaryColor
                        opacity: 0.25
                    }
                    onClicked: {
                        page.scopeOpen = false
                        if (modelData.isFolder) {
                            if (page.trashOnly) { page.restoreSearch(""); page.selectTrash(modelData.id) }
                            else { page.restoreSearch(""); page.selectFolder(modelData.id, false) }
                        } else if (modelData.isTag) { page.restoreSearch(""); page.selectTrashTag(modelData.id) }
                        else appWindow.openRecord(modelData)
                    }
                }
                VerticalScrollDecorator {}
            }
            // No records or search UI are exposed on the intermediate home page.
            Column {
                anchors.fill: parent
                visible: page.restoringDetail
                spacing: Theme.paddingLarge
                PageHeader { title: qsTr("Unlocking vault") }
                BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: parent.visible; size: BusyIndicatorSize.Medium }
            }
        }
    }
    Component {
        id: aboutPage
        Page {
            readonly property bool allowedWhileLocked: true

            SilicaFlickable {
                anchors.fill: parent
                contentHeight: aboutFields.height + Theme.paddingLarge

                Column {
                    id: aboutFields
                    width: parent.width
                    spacing: Theme.paddingLarge

                    PageHeader { title: qsTr("About") }

                    Image {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: Theme.itemSizeLarge * 1.5
                        height: width
                        source: "file:///usr/share/harbour-felisnextpassw/icons/harbour-felisnextpassw.png"
                        fillMode: Image.PreserveAspectFit
                    }

                    Column {
                        width: parent.width
                        spacing: Theme.paddingSmall

                        Label {
                            width: parent.width
                            text: "FelisNextPassw"
                            horizontalAlignment: Text.AlignHCenter
                            font.pixelSize: Theme.fontSizeLarge
                        }

                        Label {
                            width: parent.width
                            text: qsTr("Version ") + buildVersion
                            horizontalAlignment: Text.AlignHCenter
                            color: Theme.highlightColor
                        }
                    }

                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2*x
                        text: qsTr("Native Nextcloud Passwords client for Sailfish OS")
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                    }

                    FieldDivider {}

                    Column {
                        width: parent.width
                        spacing: Theme.paddingSmall

                        Label {
                            x: Theme.horizontalPageMargin
                            width: parent.width - 2*x
                            text: qsTr("Created by Michal with the assistance of Klára (AI).")
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.Wrap
                            font.pixelSize: Theme.fontSizeMedium
                        }

                        BackgroundItem {
                            width: parent.width
                            height: Theme.itemSizeSmall

                            Label {
                                anchors.centerIn: parent
                                text: qsTr("License: ") + "GPL-3.0-or-later"
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.secondaryColor
                            }

                            onClicked: Qt.openUrlExternally("https://www.gnu.org/licenses/gpl-3.0.html")
                        }
                    }

                    FieldDivider {}

                    BackgroundItem {
                        width: parent.width
                        height: Theme.itemSizeMedium

                        Column {
                            x: Theme.horizontalPageMargin
                            width: parent.width - 2*x
                            anchors.verticalCenter: parent.verticalCenter

                            Label {
                                width: parent.width
                                text: qsTr("Source code")
                                color: Theme.highlightColor
                            }

                            Label {
                                width: parent.width
                                text: "GitHub · MiPal666"
                                color: Theme.secondaryColor
                                font.pixelSize: Theme.fontSizeSmall
                            }
                        }

                        onClicked: Qt.openUrlExternally("https://github.com/MiPal666/FelisNextPassw")
                    }

                    BackgroundItem {
                        width: parent.width
                        height: Theme.itemSizeMedium

                        Column {
                            x: Theme.horizontalPageMargin
                            width: parent.width - 2*x
                            anchors.verticalCenter: parent.verticalCenter

                            Label {
                                width: parent.width
                                text: qsTr("Felis applications website")
                                color: Theme.highlightColor
                            }

                            Label {
                                width: parent.width
                                text: "apps.feliscatus.cz"
                                color: Theme.secondaryColor
                                font.pixelSize: Theme.fontSizeSmall
                            }
                        }

                        onClicked: Qt.openUrlExternally("https://apps.feliscatus.cz")
                    }

                    FieldDivider {}

                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2*x
                        text: qsTr("Part of the Felis application family")
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        font.pixelSize: Theme.fontSizeSmall
                        font.italic: true
                        color: Theme.secondaryColor
                    }
                }

                VerticalScrollDecorator {}
            }
        }
    }

    Component {
        id: lockSettingsPage
        Page {
            SilicaFlickable {
                anchors.fill: parent
                contentHeight: settingsFields.height + Theme.paddingLarge
                Column {
                    id: settingsFields; width: parent.width; spacing: Theme.paddingMedium
                    PageHeader { title: qsTr("Settings") }
                    SectionHeader { text: qsTr("Account") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: controller.state === "connected" ? controller.account : ""; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: controller.state === "connected" ? controller.server : ""; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; color: Theme.secondaryColor }
                    SectionHeader { text: qsTr("General") }
                    TextSwitch {
                        text: qsTr("Sound feedback")
                        description: qsTr("Play a sound when a value is copied")
                        checked: controller.soundEnabled
                        automaticCheck: false
                        onClicked: controller.soundEnabled = !controller.soundEnabled
                    }
                    SectionHeader { text: qsTr("Auto-lock") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; wrapMode: Text.Wrap; text: qsTr("Lock when the application is in the background for:") }
                    ComboBox {
                        label: qsTr("Delay")
                        currentIndex: [0, 30, 60, 300].indexOf(controller.lockSeconds)
                        menu: ContextMenu {
                            MenuItem { text: qsTr("Immediately"); onClicked: controller.lockSeconds = 0 }
                            MenuItem { text: qsTr("30 seconds"); onClicked: controller.lockSeconds = 30 }
                            MenuItem { text: qsTr("1 minute"); onClicked: controller.lockSeconds = 60 }
                            MenuItem { text: qsTr("5 minutes"); onClicked: controller.lockSeconds = 300 }
                        }
                    }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; wrapMode: Text.Wrap; color: Theme.secondaryColor; text: qsTr("Turning off the screen or locking the phone locks the vault immediately. Copied values are cleared after 30 seconds, when the screen turns off, on device or manual lock, or when the app exits. If system monitoring is unavailable, leaving the app locks it immediately.") }
                }
            }
        }
    }
    Component {
        id: signOutDialog
        Dialog {
            id: confirmation
            canAccept: !controller.vaultBusy && ["connected", "storeError", "revokeError", "pinSetup"].indexOf(controller.state) >= 0
            onAccepted: if (canAccept) controller.logout()
            SilicaFlickable {
                anchors.fill: parent
                contentHeight: confirmationContent.height + Theme.paddingLarge
                Column {
                    id: confirmationContent
                    width: parent.width
                    spacing: Theme.paddingLarge
                    DialogHeader { title: qsTr("Sign out?"); acceptText: qsTr("Sign out"); cancelText: qsTr("Cancel") }
                    Text {
                        width: parent.width
                        height: Theme.fontSizeLarge * 4.5
                        horizontalAlignment: Text.AlignHCenter
                        verticalAlignment: Text.AlignVCenter
                        text: "!"
                        color: Theme.primaryColor
                        font.pixelSize: Math.round(Theme.fontSizeLarge * 3.5)
                        font.bold: true
                    }
                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2*x
                        text: qsTr("Do you really want to sign out?")
                        wrapMode: Text.Wrap
                    }
                    Label {
                        x: Theme.horizontalPageMargin
                        width: parent.width - 2*x
                        text: qsTr("Your Nextcloud app password will be revoked and your saved login removed. You will need to sign in again.")
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
    }
    Component {
        id: resetPinDialog
        Dialog {
            readonly property bool allowedWhileLocked: true
            canAccept: controller.state === "locked" && revoked.checked
            onAccepted: if (canAccept) controller.resetLocked()
            SilicaFlickable {
                anchors.fill: parent
                contentHeight: resetFields.height + Theme.paddingLarge
                Column {
                    id: resetFields; width: parent.width; spacing: Theme.paddingLarge
                    DialogHeader { title: qsTr("Reset login?"); acceptText: qsTr("Reset"); cancelText: qsTr("Cancel") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; wrapMode: Text.Wrap; text: qsTr("The PIN cannot be recovered. First revoke this app password in Nextcloud security settings. Resetting here only deletes the local encrypted login.") }
                    TextSwitch { id: revoked; text: qsTr("I revoked the app password on Nextcloud") }
                }
            }
        }
    }
    Component {
        id: detailPage
        Page {
            id: detail
            property string recordId: ""
            property int recordRow: -1
            property string recordLabel: ""
            property string recordUser: ""
            property string recordUrl: ""
            property bool recordFavorite: false
            property bool recordTrashed: false
            property bool recordInheritedTrash: false
            property bool trashTagView: appWindow.homePage ? appWindow.homePage.inTrashTag : false
            property string recordNotes: ""
            property string recordTags: ""
            property var recordTagItems: []
            property string recordFolder: ""
            property var recordCustomFields: []
            property int revealedCustomIndex: -1
            property string revealedCustomValue: ""
            property string revealedPassword: ""
            property bool revealed: false
            property bool actionsEnabled: controller.state === "connected" && !controller.vaultBusy && !appWindow.lifecycleBusy && status === PageStatus.Active && Qt.application.active && recordId.length > 0 && recordRow >= 0
            property string refreshError: ""
            function refreshRecord(success) {
                hidePassword(); clearNotice()
                if (controller.state !== "connected" || !recordId.length) return
                var r = success ? controller.recordForId(recordId) : null
                if (!r || r.row === undefined || r.row < 0) {
                    recordRow = -1; recordLabel = ""; recordUser = ""; recordUrl = ""
                    recordNotes = ""; recordTags = ""; recordTagItems = []; recordFolder = ""; recordFavorite = false; recordTrashed = false; recordInheritedTrash = false; recordCustomFields = []
                    refreshError = success ? qsTr("Record no longer available.") : controller.vaultMessage
                    return
                }
                var values = appWindow.detailProperties(r)
                recordRow = values.recordRow; recordLabel = values.recordLabel; recordUser = values.recordUser
                recordUrl = values.recordUrl; recordFavorite = values.recordFavorite; recordNotes = values.recordNotes
                recordTags = values.recordTags; recordTagItems = values.recordTagItems; recordFolder = values.recordFolder; recordTrashed = values.recordTrashed; recordInheritedTrash = values.recordInheritedTrash; recordCustomFields = values.recordCustomFields; refreshError = ""
            }
            function hidePassword() {
                revealed = false; revealedPassword = ""
                revealedCustomIndex = -1; revealedCustomValue = ""
                hideTimer.stop()
            }
            function copyCustom(index) {
                if (!actionsEnabled) return
                var key = "custom:" + index
                if (controller.copyCustomField(recordId, index)) showNotice(key, "")
                else showNotice(key, qsTr("Nothing to copy"))
            }
            function toggleCustom(index) {
                if (!actionsEnabled) return
                var wasRevealed = revealedCustomIndex === index
                hidePassword()
                if (wasRevealed) return
                var value = controller.revealCustomField(recordId, index)
                if (!value.length) { showNotice("custom:" + index, qsTr("No value available")); return }
                revealedCustomValue = value; revealedCustomIndex = index
                hideTimer.restart()
            }
            property string noticeField: ""
            property string noticeError: ""
            function clearNotice() { noticeTimer.stop(); noticeField = ""; noticeError = "" }
            function showNotice(field, error) {
                noticeError = error || ""
                noticeField = field
                noticeTimer.restart()
            }
            function copied(field) { return noticeField === field && noticeError.length === 0 }
            function errorFor(field) { return noticeField === field ? noticeError : "" }
            function copy(field) {
                if (!actionsEnabled) return
                if (controller.copyRecordField(recordId, field)) {
                    showNotice(field, "")
                } else showNotice(field, qsTr("Nothing to copy"))
            }
            function togglePassword() {
                if (!actionsEnabled) return
                if (revealed) { hidePassword(); return }
                hidePassword()
                var value = controller.passwordForRecord(recordId)
                if (!value.length) { showNotice("password", qsTr("No password available")); return }
                revealedPassword = value
                revealed = true
                hideTimer.restart()
            }
            onStatusChanged: {
                if (status !== PageStatus.Active) { hidePassword(); clearNotice() }
                else if (controller.state === "connected" && appWindow.resumeRecordId === recordId && recordId.length)
                    appWindow.cancelResume()
            }
            Connections {
                target: Qt.application
                onActiveChanged: if (!Qt.application.active) { detail.hidePassword(); detail.clearNotice() }
            }
            Connections {
                target: controller
                onVaultChanged: { detail.hidePassword(); detail.clearNotice() }
                onAboutToLock: { detail.hidePassword(); detail.clearNotice(); detail.recordCustomFields = []; detail.recordTagItems = [] }
                onVaultLoadCompleted: detail.refreshRecord(success)
                onChanged: if (controller.state !== "connected") {
                    detail.hidePassword()
                    detail.recordId = ""; detail.recordRow = -1
                    detail.recordLabel = ""; detail.recordUser = ""; detail.recordUrl = ""
                    detail.recordNotes = ""; detail.recordTags = ""; detail.recordTagItems = []; detail.recordFolder = ""; detail.recordFavorite = false; detail.recordTrashed = false; detail.recordInheritedTrash = false; detail.recordCustomFields = []
                    detail.clearNotice(); detail.refreshError = ""
                }
            }
            Timer { id: hideTimer; interval: 15000; repeat: false; onTriggered: detail.hidePassword() }
            SilicaFlickable {
                anchors.fill: parent
                visible: controller.state === "connected"
                contentHeight: fields.height + Theme.paddingLarge
                PullDownMenu {
                    MenuItem {
                        text: qsTr("Lock now")
                        enabled: controller.state === "connected"
                        onClicked: controller.lockNow()
                    }
                    MenuItem { text: qsTr("Refresh"); visible: detail.recordRow < 0; enabled: !controller.vaultBusy; onClicked: controller.refresh() }
                    MenuItem {
                        text: qsTr("New password")
                        visible: !detail.trashTagView && !detail.recordTrashed
                        enabled: detail.actionsEnabled && controller.canWrite
                        onClicked: {
                            var r = controller.recordForId(detail.recordId)
                            if (!r || r.row === undefined || r.row < 0) return
                            detail.hidePassword(); detail.clearNotice()
                            pageStack.push(editPage, {initialFolderId: r.folderId || Folders.rootId})
                        }
                    }
                    MenuItem { text: qsTr("Delete"); visible: !detail.trashTagView && !detail.recordTrashed; enabled: detail.actionsEnabled && controller.canManageRecord(detail.recordId, "trash"); onClicked: appWindow.confirmLifecycle(detail.recordId, "trash") }
                    MenuItem {
                        text: qsTr("Edit")
                        visible: !detail.trashTagView && !detail.recordTrashed
                        enabled: detail.actionsEnabled && controller.canWrite && controller.canEditRecord(detail.recordId)
                        onClicked: { detail.hidePassword(); detail.clearNotice(); pageStack.push(editPage, {recordId: detail.recordId, returnDetail: detail}) }
                    }
                    MenuItem { text: qsTr("Delete permanently"); visible: !detail.trashTagView && detail.recordTrashed && !detail.recordInheritedTrash; enabled: detail.actionsEnabled && controller.canManageRecord(detail.recordId, "purge"); onClicked: appWindow.confirmLifecycle(detail.recordId, "purge") }
                    MenuItem { text: qsTr("Restore"); visible: !detail.trashTagView && detail.recordTrashed && !detail.recordInheritedTrash; enabled: detail.actionsEnabled && controller.canManageRecord(detail.recordId, "restore"); onClicked: appWindow.confirmLifecycle(detail.recordId, "restore") }
                }
                Column {
                    id: fields; width: parent.width; spacing: Theme.paddingSmall
                    PageHeader { title: qsTr("Password details") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: detail.trashTagView; text: qsTr("Viewing a deleted tag. Passwords are not deleted by deleting a tag."); wrapMode: Text.Wrap; color: Theme.secondaryColor }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: detail.recordTrashed; text: detail.recordInheritedTrash ? qsTr("This password is in a deleted folder. Restore the folder to edit it.") : qsTr("This password is in the trash."); wrapMode: Text.Wrap; color: Theme.highlightColor }
                    BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: appWindow.lifecycleBusy; visible: running; size: BusyIndicatorSize.Medium }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: appWindow.lifecycleError.length > 0; text: controller.displayMessage(appWindow.lifecycleError); textFormat: Text.PlainText; wrapMode: Text.Wrap; color: Theme.highlightColor }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: detail.refreshError.length > 0; text: controller.displayMessage(detail.refreshError); wrapMode: Text.Wrap; color: Theme.highlightColor }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: controller.writeWarning.length > 0; text: visible ? controller.displayMessage(controller.writeWarning) : ""; wrapMode: Text.Wrap; textFormat: Text.PlainText; color: Theme.highlightColor }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; visible: controller.writeWarning.length > 0 || appWindow.lifecycleError.length > 0; text: qsTr("Dismiss"); onClicked: { appWindow.lifecycleError = ""; controller.dismissWriteWarning() } }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: (detail.recordFavorite ? "★  " : "") + detail.recordLabel; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; font.pixelSize: Theme.fontSizeLarge }
                    FieldCaption { text: qsTr("Username") }
                    Item {
                        id: userRow
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        height: Math.max(Theme.iconSizeMedium + 2*Theme.paddingSmall, userValue.implicitHeight + Theme.paddingSmall)
                        Label {
                            id: userValue
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - userCopyIcon.width - Theme.paddingMedium - userFeedback.reservedWidth)
                            text: detail.recordUser.length ? detail.recordUser : "—"
                            color: userTap.pressed ? Theme.highlightColor : Theme.primaryColor
                            textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                        }
                        Image {
                            id: userCopyIcon
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.iconSizeSmall; height: width
                            source: "image://theme/icon-s-clipboard?" + Theme.secondaryColor
                            visible: detail.recordUser.length > 0 && !detail.copied("username")
                        }
                        // Measure the unwrapped value; reserve the feedback slot only when it fits.
                        Text {
                            id: userMeasure
                            visible: false
                            text: userValue.text
                            textFormat: Text.PlainText
                            font: userValue.font
                        }
                        Label {
                            id: userFeedback
                            property real reservedWidth: userMeasure.implicitWidth + implicitWidth + userCopyIcon.width + Theme.paddingMedium + Theme.paddingSmall <= parent.width ? implicitWidth + Theme.paddingSmall : 0
                            anchors.right: userCopyIcon.left
                            anchors.rightMargin: Theme.paddingSmall
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, reservedWidth - Theme.paddingSmall)
                            text: qsTr("Copied")
                            font.pixelSize: Theme.fontSizeExtraSmall
                            color: Theme.highlightColor
                            visible: reservedWidth > 0
                            opacity: detail.copied("username") ? 1 : 0
                        }
                        Label {
                            anchors.fill: userCopyIcon
                            text: "✓"
                            font.pixelSize: userCopyIcon.width
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            color: Theme.highlightColor
                            visible: detail.copied("username")
                        }
                        MouseArea {
                            id: userTap; anchors.fill: parent
                            enabled: detail.actionsEnabled && detail.recordUser.length > 0
                            onClicked: detail.copy("username")
                        }
                    }
                    Label {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        text: detail.errorFor("username"); visible: text.length > 0
                        textFormat: Text.PlainText; wrapMode: Text.Wrap
                        color: Theme.highlightColor; font.pixelSize: Theme.fontSizeSmall
                    }
                    FieldDivider {}
                    FieldCaption { text: qsTr("Password") }
                    Item {
                        id: passwordRow
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        height: Math.max(Theme.iconSizeMedium + 2*Theme.paddingSmall, passwordValue.implicitHeight + Theme.paddingSmall)
                        Item {
                            id: passwordCopyArea
                            anchors.left: parent.left
                            anchors.right: eyeButton.left
                            height: parent.height
                            Label {
                                id: passwordValue
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(0, parent.width - passCopyIcon.width - 2*Theme.paddingMedium - passFeedback.reservedWidth)
                                text: detail.revealed ? detail.revealedPassword : "••••••••"
                                color: passTap.pressed ? Theme.highlightColor : Theme.primaryColor
                                textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                            }
                            Image {
                                id: passCopyIcon
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.paddingMedium
                                anchors.verticalCenter: parent.verticalCenter
                                width: Theme.iconSizeSmall; height: width
                                visible: !detail.copied("password")
                                source: "image://theme/icon-s-clipboard?" + Theme.secondaryColor
                            }
                            // Measure the unwrapped value; reserve the feedback slot only when it fits.
                            Text {
                                id: passMeasure
                                visible: false
                                text: passwordValue.text
                                textFormat: Text.PlainText
                                font: passwordValue.font
                            }
                            Label {
                                id: passFeedback
                                property real reservedWidth: passMeasure.implicitWidth + implicitWidth + passCopyIcon.width + 2*Theme.paddingMedium + Theme.paddingSmall <= parent.width ? implicitWidth + Theme.paddingSmall : 0
                                anchors.right: passCopyIcon.left
                                anchors.rightMargin: Theme.paddingSmall
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.max(0, reservedWidth - Theme.paddingSmall)
                                text: qsTr("Copied")
                                font.pixelSize: Theme.fontSizeExtraSmall
                                color: Theme.highlightColor
                                visible: reservedWidth > 0
                                opacity: detail.copied("password") ? 1 : 0
                            }
                            Label {
                                anchors.fill: passCopyIcon
                                text: "✓"
                                font.pixelSize: passCopyIcon.width
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                                color: Theme.highlightColor
                                visible: detail.copied("password")
                            }
                            MouseArea {
                                id: passTap; anchors.fill: parent
                                enabled: detail.actionsEnabled
                                onClicked: detail.copy("password")
                            }
                        }
                        IconButton {
                            id: eyeButton
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.itemSizeSmall; height: parent.height
                            icon.source: "image://theme/" + (detail.revealed ? "icon-splus-hide-password" : "icon-splus-show-password")
                            enabled: detail.actionsEnabled
                            onClicked: detail.togglePassword()
                        }
                    }
                    Label {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        text: detail.errorFor("password"); visible: text.length > 0
                        textFormat: Text.PlainText; wrapMode: Text.Wrap
                        color: Theme.highlightColor; font.pixelSize: Theme.fontSizeSmall
                    }
                    FieldDivider {}
                    FieldCaption { text: "URL" }
                    Item {
                        id: urlRow
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        height: Math.max(Theme.iconSizeMedium + 2*Theme.paddingSmall, urlValue.implicitHeight + Theme.paddingSmall)
                        Label {
                            id: urlValue
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, parent.width - urlIcon.width - Theme.paddingMedium - urlFeedback.reservedWidth)
                            text: detail.recordUrl.length ? detail.recordUrl : "—"
                            color: urlTap.pressed ? Theme.primaryColor : Theme.highlightColor
                            textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                        }
                        Image {
                            id: urlIcon
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: Theme.iconSizeMedium; height: width
                            source: "image://theme/icon-m-link?" + Theme.highlightColor
                            visible: detail.recordUrl.length > 0 && !detail.copied("url")
                        }
                        // Measure the unwrapped value; reserve the feedback slot only when it fits.
                        Text {
                            id: urlMeasure
                            visible: false
                            text: urlValue.text
                            textFormat: Text.PlainText
                            font: urlValue.font
                        }
                        Label {
                            id: urlFeedback
                            property real reservedWidth: urlMeasure.implicitWidth + implicitWidth + urlIcon.width + Theme.paddingMedium + Theme.paddingSmall <= parent.width ? implicitWidth + Theme.paddingSmall : 0
                            anchors.right: urlIcon.left
                            anchors.rightMargin: Theme.paddingSmall
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.max(0, reservedWidth - Theme.paddingSmall)
                            text: qsTr("Copied")
                            font.pixelSize: Theme.fontSizeExtraSmall
                            color: Theme.highlightColor
                            visible: reservedWidth > 0
                            opacity: detail.copied("url") ? 1 : 0
                        }
                        Label {
                            anchors.fill: urlIcon
                            text: "✓"
                            font.pixelSize: urlIcon.width
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            color: Theme.highlightColor
                            visible: detail.copied("url")
                        }
                        MouseArea {
                            id: urlTap; anchors.fill: parent
                            enabled: detail.actionsEnabled && detail.recordUrl.length > 0
                            onClicked: {
                                detail.hidePassword()
                                detail.clearNotice()
                                if (!controller.openRecordUrl(detail.recordId)) detail.showNotice("url", qsTr("Cannot open URL. Use an HTTP or HTTPS address."))
                            }
                            onPressAndHold: detail.copy("url")
                        }
                    }
                    Label {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        text: detail.errorFor("url"); visible: text.length > 0
                        wrapMode: Text.Wrap; textFormat: Text.PlainText
                        color: Theme.highlightColor; font.pixelSize: Theme.fontSizeSmall
                    }
                    Timer { id: noticeTimer; interval: 2000; repeat: false; onTriggered: detail.clearNotice() }
                    FieldDivider { visible: detail.recordNotes.length > 0 }
                    FieldCaption { text: qsTr("Notes"); visible: detail.recordNotes.length > 0 }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: detail.recordNotes.length > 0; text: detail.recordNotes; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere }
                    FieldDivider { visible: detail.recordCustomFields.length > 0 }
                    SectionHeader { text: qsTr("Custom fields"); visible: detail.recordCustomFields.length > 0 }
                    Repeater {
                        model: detail.recordCustomFields
                        delegate: Column {
                            id: customRow
                            property int fieldIndex: modelData.fieldIndex
                            property bool secretField: modelData.secret
                            property string feedbackKey: "custom:" + fieldIndex
                            property bool isRevealed: secretField && detail.revealedCustomIndex === fieldIndex
                            x: Theme.horizontalPageMargin; width: fields.width - 2*x
                            spacing: Theme.paddingSmall
                            Label {
                                width: parent.width
                                text: modelData.label.length ? modelData.label : qsTr("Custom field")
                                textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                                font.pixelSize: Theme.fontSizeSmall; color: Theme.highlightColor
                            }
                            Item {
                                width: parent.width
                                height: Math.max(Theme.iconSizeMedium + 2*Theme.paddingSmall, customValue.implicitHeight + Theme.paddingSmall)
                                Label {
                                    id: customValue
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, customCopyIcon.x - Theme.paddingMedium - customFeedback.reservedWidth)
                                    text: !modelData.hasValue ? "—" : customRow.secretField ? (customRow.isRevealed ? detail.revealedCustomValue : "••••••••") : modelData.value
                                    textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere
                                }
                                Image {
                                    id: customCopyIcon
                                    anchors.right: parent.right
                                    anchors.rightMargin: customRow.secretField ? Theme.itemSizeSmall : 0
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.iconSizeSmall; height: width
                                    source: "image://theme/icon-s-clipboard?" + Theme.secondaryColor
                                    visible: modelData.hasValue && !detail.copied(customRow.feedbackKey)
                                }
                                Text {
                                    id: customMeasure
                                    visible: false; text: customValue.text; textFormat: Text.PlainText; font: customValue.font
                                }
                                Label {
                                    id: customFeedback
                                    property real reservedWidth: customMeasure.implicitWidth + implicitWidth + customCopyIcon.width + Theme.paddingMedium + Theme.paddingSmall + (customRow.secretField ? Theme.itemSizeSmall : 0) <= parent.width ? implicitWidth + Theme.paddingSmall : 0
                                    anchors.right: customCopyIcon.left; anchors.rightMargin: Theme.paddingSmall
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: Math.max(0, reservedWidth - Theme.paddingSmall)
                                    text: qsTr("Copied"); font.pixelSize: Theme.fontSizeExtraSmall; color: Theme.highlightColor
                                    visible: reservedWidth > 0
                                    opacity: detail.copied(customRow.feedbackKey) ? 1 : 0
                                }
                                Label {
                                    anchors.fill: customCopyIcon
                                    text: "✓"; font.pixelSize: customCopyIcon.width
                                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                                    color: Theme.highlightColor; visible: detail.copied(customRow.feedbackKey)
                                }
                                MouseArea {
                                    anchors.left: parent.left; anchors.top: parent.top; anchors.bottom: parent.bottom
                                    anchors.right: parent.right; anchors.rightMargin: customRow.secretField ? Theme.itemSizeSmall : 0
                                    enabled: detail.actionsEnabled && modelData.hasValue
                                    onClicked: detail.copyCustom(customRow.fieldIndex)
                                }
                                IconButton {
                                    anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                    width: Theme.itemSizeSmall; height: parent.height
                                    visible: customRow.secretField
                                    enabled: detail.actionsEnabled && modelData.hasValue
                                    icon.source: "image://theme/" + (customRow.isRevealed ? "icon-splus-hide-password" : "icon-splus-show-password")
                                    onClicked: detail.toggleCustom(customRow.fieldIndex)
                                }
                            }
                            Label {
                                width: parent.width
                                text: detail.errorFor(customRow.feedbackKey); visible: text.length > 0
                                textFormat: Text.PlainText; wrapMode: Text.Wrap
                                font.pixelSize: Theme.fontSizeSmall; color: Theme.highlightColor
                            }
                        }
                    }
                    FieldDivider {}
                    SectionHeader { text: qsTr("Organization") }
                    FieldCaption { text: qsTr("Folder") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: detail.recordFolder; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere }
                    FieldCaption { text: qsTr("Tags"); visible: detail.recordTags.length > 0 }
                    Flow {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x; spacing: Theme.paddingMedium; visible: detail.recordTagItems.length > 0
                        Repeater { model: detail.recordTagItems; TagChip { maximumWidth: fields.width - 2*Theme.horizontalPageMargin; label: modelData.label; dotColor: modelData.color } }
                    }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: detail.recordTagItems.length === 0 && detail.recordTags.length > 0; text: detail.recordTags; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere }
                }
                VerticalScrollDecorator {}
            }
        }
    }
    Component {
        id: editPage
        Page {
            id: editor
            property string recordId: ""
            property string revision: ""
            property var returnDetail: null
            property string initialFolderId: Folders.rootId
            property bool editingExisting: false
            property string resumeOnLockId: editingExisting ? recordId : ""
            property bool refreshing: false
            property bool navigationReady: false
            property bool navigationStarted: false
            property bool writeAccepted: false
            property bool operationBusy: saving || refreshing || navigationReady
            property string folderId: Folders.rootId
            property var tagIds: []
            property var folderOptions: []
            property var tagOptions: []
            property bool initialized: false
            property bool dirty: false
            property bool saving: false
            property bool retryBlocked: false
            property bool validDraft: false
            property bool folderOpen: false
            property bool tagsExpanded: false
            property string errorMessage: ""
            property bool editingEnabled: initialized && validDraft && !saving && !retryBlocked && controller.state === "connected"
            property bool urlValid: controller.validRecordUrl(urlEdit.text)
            // Do not let PageStack pop a draft or an in-flight write behind our back.
            backNavigation: false
            forwardNavigation: false
            property bool canSubmit: editingEnabled && controller.canWrite && titleEdit.text.trim().length > 0 && passEdit.text.length > 0 && urlValid
            property bool canCancel: !saving && !refreshing && !navigationReady && controller.state === "connected"
            property bool draftCopied: false
            QtObject { id: showPassword; property bool checked: false }
            Timer { id: draftCopyFeedback; interval: 1500; repeat: false; onTriggered: editor.draftCopied = false }
            Timer { id: draftRevealTimer; interval: 15000; repeat: false; onTriggered: showPassword.checked = false }
            onStatusChanged: {
                if (status !== PageStatus.Active) { showPassword.checked = false; draftRevealTimer.stop(); draftCopied = false; draftCopyFeedback.stop() }
                if (status === PageStatus.Inactive && navigationStarted) clearDraft()
            }
            function openGenerator() {
                if (!editingEnabled || !Qt.application.active || pageStack.busy) return
                hideKeyboard(); showPassword.checked = false
                pageStack.push(generatorPage, {editorPage: editor})
            }
            function applyGeneratedPassword(value) {
                if (!editingEnabled || !Qt.application.active || !value || !value.length) return false
                passEdit.text = value; showPassword.checked = false; markDirty()
                return true
            }
            function toggleDraftPassword() {
                if (!editingEnabled || !Qt.application.active) return
                showPassword.checked = !showPassword.checked
                if (showPassword.checked) draftRevealTimer.restart(); else draftRevealTimer.stop()
            }
            function markDirty() { if (initialized && validDraft) dirty = true }
            function hideKeyboard() {
                Qt.inputMethod.commit()
                titleEdit.focus = false; userEdit.focus = false; passEdit.focus = false; urlEdit.focus = false; notesEdit.focus = false
                Qt.inputMethod.hide()
            }
            function clearDraft() {
                initialized = false; validDraft = false
                hideKeyboard()
                titleEdit.text = ""; userEdit.text = ""; passEdit.text = ""; urlEdit.text = ""; notesEdit.text = ""
                showPassword.checked = false; favoriteEdit.checked = false
                folderId = Folders.rootId; tagIds = []; folderOptions = []; tagOptions = []; revision = ""
                dirty = false; folderOpen = false; tagsExpanded = false
            }
            function folderLabel() {
                for (var i = 0; i < folderOptions.length; ++i) if (folderOptions[i].id === folderId) return folderOptions[i].id === Folders.rootId ? qsTr("Root folder") : folderOptions[i].label
                return qsTr("Root folder")
            }
            function toggleTag(id) {
                if (!editingEnabled) return
                var next = tagIds.slice(0), idx = next.indexOf(id)
                if (idx === -1) next.push(id); else next.splice(idx, 1)
                tagIds = next; markDirty()
            }
            function submit() {
                if (!editingEnabled || !controller.canWrite || !Qt.application.active) return
                hideKeyboard(); showPassword.checked = false
                if (!controller.validRecordUrl(urlEdit.text)) return
                saving = true; errorMessage = ""
                var error = controller.saveRecord(recordId, revision, titleEdit.text, userEdit.text, passEdit.text, urlEdit.text, notesEdit.text, favoriteEdit.checked, folderId, tagIds)
                if (error.length) { saving = false; errorMessage = error }
            }
            function cancelConfirmed() {
                if (saving || refreshing || navigationReady || controller.state !== "connected") return
                var needsRefresh = retryBlocked
                var id = recordId
                if (needsRefresh) refreshAfterWrite(id)
                else { clearDraft(); cancelTimer.restart() }
            }
            function cancelEdit() {
                if (saving || refreshing || navigationReady || controller.state !== "connected") return
                hideKeyboard(); showPassword.checked = false
                if (retryBlocked) cancelConfirmed()
                else if (dirty) pageStack.push(discardEditDialog, {editorPage: editor, recordId: recordId})
                else cancelConfirmed()
            }
            function refreshAfterWrite(id) {
                if (controller.state !== "connected" || controller.vaultBusy) return
                recordId = id || ""
                refreshing = true; navigationReady = false; errorMessage = ""; retryBlocked = true
                controller.refresh()
            }
            Timer {
                id: finishWriteNavigation; interval: 50; repeat: false
                onTriggered: {
                    if (!editor.navigationReady || editor.navigationStarted || controller.state !== "connected") return
                    if (!Qt.application.active) return
                    if (pageStack.busy || pageStack.currentPage !== editor) { restart(); return }
                    if (editor.returnDetail) {
                        editor.navigationStarted = true
                        // Same detail instance; its load-completed handler updates it in place.
                        pageStack.pop(editor.returnDetail)
                    } else if (editor.recordId.length) {
                        var r = controller.recordForId(editor.recordId)
                        if (r && r.row !== undefined && r.row >= 0) {
                            editor.navigationStarted = true
                            pageStack.replaceAbove(appWindow.homePage, detailPage, appWindow.detailProperties(r))
                        } else { editor.navigationReady = false; editor.errorMessage = qsTr("Saved record unavailable. Refresh and check Nextcloud."); editor.retryBlocked = true }
                    } else { editor.navigationStarted = true; pageStack.pop() }
                }
            }
            Timer {
                id: cancelTimer; interval: 50; repeat: false
                onTriggered: {
                    if (controller.state !== "connected") return
                    if (pageStack.busy || pageStack.currentPage !== editor) { restart(); return }
                    pageStack.pop()
                }
            }
            Component.onCompleted: {
                editingExisting = recordId.length > 0
                var fs = controller.folders
                folderOptions = Folders.parentChoices(fs, "")
                tagOptions = controller.tags
                if (!controller.canWrite) { errorMessage = qsTr("Vault unavailable. Refresh first."); initialized = true; return }
                if (recordId.length) {
                    var r = controller.editRecord(recordId)
                    if (!r || !r.revision) { errorMessage = qsTr("This record cannot be edited in this build."); initialized = true; return }
                    revision = r.revision; titleEdit.text = r.label; userEdit.text = r.username; passEdit.text = r.password; urlEdit.text = r.url; notesEdit.text = r.notes
                    favoriteEdit.checked = r.favorite; folderId = r.folderId
                    var selected = []
                    for (var j = 0; j < r.tagIds.length; ++j) selected.push(r.tagIds[j])
                    tagIds = selected
                } else {
                    folderId = Folders.path(fs, initialFolderId) !== null ? initialFolderId : Folders.rootId
                    favoriteEdit.checked = false
                }
                validDraft = true; initialized = true; dirty = false
            }
            Connections {
                target: controller
                onAboutToLock: {
                    cancelTimer.stop(); finishWriteNavigation.stop()
                    editor.refreshing = false; editor.navigationReady = false
                    editor.clearDraft(); editor.errorMessage = ""; editor.saving = false
                }
                onChanged: if (controller.state !== "connected") { finishWriteNavigation.stop(); editor.refreshing = false; editor.navigationReady = false; editor.clearDraft(); editor.saving = false; editor.errorMessage = "" }
                onVaultLoadCompleted: {
                    if (!editor.refreshing || controller.state !== "connected") return
                    if (!success) { editor.refreshing = false; editor.errorMessage = controller.vaultMessage; return }
                    editor.navigationReady = true
                    editor.refreshing = false
                    finishWriteNavigation.restart()
                }
                onWriteCompleted: {
                    if (!editor.saving || controller.state !== "connected") return
                    if (success) {
                        editor.recordId = savedId
                        // Keep the disabled, masked form visible through refresh and navigation.
                        // Lock still clears it synchronously; normal page removal destroys it.
                        editor.dirty = false
                        editor.writeAccepted = true
                        showPassword.checked = false
                        editor.refreshAfterWrite(savedId)
                    } else {
                        editor.retryBlocked = true
                        editor.errorMessage = message
                    }
                    editor.saving = false
                }
            }
            Connections {
                target: Qt.application
                onActiveChanged: {
                    if (!Qt.application.active) { showPassword.checked = false; draftRevealTimer.stop(); editor.draftCopied = false; draftCopyFeedback.stop(); editor.hideKeyboard() }
                    else if (editor.navigationReady) finishWriteNavigation.restart()
                }
            }
            ActionFlickable {
                id: editView
                anchors.fill: parent
                visible: controller.state === "connected"
                opacity: editor.operationBusy ? 0.15 : 1
                enabled: !editor.operationBusy
                gestureEnabled: editor.status === PageStatus.Active && Qt.application.active && editor.canCancel && !pageStack.busy
                acceptEnabled: editor.canSubmit
                cancelEnabled: editor.canCancel
                onAcceptRequested: editor.submit()
                onCancelRequested: editor.cancelEdit()
                contentHeight: editFields.height + Theme.paddingLarge
                Column {
                    id: editFields; x: editView.horizontalInset; width: editView.width; spacing: Theme.paddingSmall
                    ActionHeader {
                        title: editor.editingExisting ? qsTr("Edit password") : qsTr("New password")
                        cancelText: editor.retryBlocked && !editor.operationBusy ? qsTr("Refresh") : qsTr("Cancel")
                        acceptText: qsTr("Save")
                        cancelEnabled: editor.canCancel
                        acceptEnabled: editor.canSubmit
                        onCancelRequested: editor.cancelEdit()
                        onAcceptRequested: editor.submit()
                    }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: editor.errorMessage.length > 0; text: controller.displayMessage(editor.errorMessage); textFormat: Text.PlainText; wrapMode: Text.Wrap; color: Theme.highlightColor }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: !editor.retryBlocked || editor.operationBusy; text: qsTr("Unsaved changes will be lost when the application locks."); font.pixelSize: Theme.fontSizeSmall; color: Theme.secondaryColor; wrapMode: Text.Wrap }
                    Column {
                        width: parent.width; spacing: Theme.paddingSmall; visible: editor.validDraft
                        FieldCaption { text: qsTr("Title") }
                        TextField { id: titleEdit; width: parent.width; label: ""; labelVisible: false; placeholderText: qsTr("Title (required)"); enabled: editor.editingEnabled; inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData; onTextChanged: editor.markDirty() }
                        FieldCaption { text: qsTr("Username") }
                        TextField { id: userEdit; width: parent.width; label: ""; labelVisible: false; placeholderText: qsTr("Username"); enabled: editor.editingEnabled; inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase; onTextChanged: editor.markDirty() }
                        FieldCaption { text: qsTr("Password") }
                        Row {
                            width: parent.width
                            TextField { id: passEdit; width: Math.max(0, parent.width - 3*Theme.itemSizeSmall - Theme.paddingSmall); label: ""; labelVisible: false; placeholderText: qsTr("Password (required)"); enabled: editor.editingEnabled; echoMode: showPassword.checked ? TextInput.Normal : TextInput.Password; inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData | Qt.ImhNoAutoUppercase; onTextChanged: { editor.markDirty(); editor.draftCopied = false } }
                            BackgroundItem {
                                id: generatorIcon; width: Theme.itemSizeSmall; height: Theme.itemSizeSmall; anchors.verticalCenter: parent.verticalCenter
                                enabled: editor.editingEnabled
                                onClicked: editor.openGenerator()
                                Canvas {
                                    anchors.centerIn: parent; width: Theme.iconSizeSmall; height: width
                                    property color ink: generatorIcon.highlighted ? Theme.highlightColor : Theme.primaryColor
                                    onInkChanged: requestPaint()
                                    onPaint: {
                                        var ctx = getContext("2d"), w = width, h = height
                                        ctx.clearRect(0, 0, w, h); ctx.strokeStyle = ink; ctx.fillStyle = ink
                                        ctx.lineWidth = Math.max(1.5, w*0.07)
                                        ctx.strokeRect(w*0.13, h*0.13, w*0.74, h*0.74)
                                        var dots = [[0.32,0.32],[0.68,0.32],[0.5,0.5],[0.32,0.68],[0.68,0.68]]
                                        for (var i=0; i<dots.length; ++i) { ctx.beginPath(); ctx.arc(w*dots[i][0],h*dots[i][1],w*0.065,0,2*Math.PI); ctx.fill() }
                                    }
                                }
                            }
                            IconButton {
                                width: Theme.itemSizeSmall; height: width; anchors.verticalCenter: parent.verticalCenter
                                enabled: editor.editingEnabled && passEdit.text.length > 0
                                icon.source: editor.draftCopied ? "" : "image://theme/icon-s-clipboard"
                                Label { anchors.centerIn: parent; visible: editor.draftCopied; text: "✓"; color: Theme.highlightColor }
                                onClicked: if (controller.copyDraftPassword(passEdit.text)) { editor.draftCopied = true; draftCopyFeedback.restart() }
                            }
                            IconButton {
                                width: Theme.itemSizeSmall; height: width; anchors.verticalCenter: parent.verticalCenter
                                icon.source: "image://theme/" + (showPassword.checked ? "icon-splus-hide-password" : "icon-splus-show-password")
                                enabled: editor.editingEnabled && passEdit.text.length > 0; onClicked: editor.toggleDraftPassword()
                            }
                        }
                        FieldCaption { text: "URL" }
                        TextField { id: urlEdit; width: parent.width; label: ""; labelVisible: false; placeholderText: "https://..."; enabled: editor.editingEnabled; errorHighlight: !editor.urlValid; inputMethodHints: Qt.ImhUrlCharactersOnly | Qt.ImhNoPredictiveText | Qt.ImhSensitiveData; onTextChanged: editor.markDirty() }
                        Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: editor.initialized && !editor.urlValid; text: qsTr("Enter a valid URL"); font.pixelSize: Theme.fontSizeSmall; color: Theme.highlightColor; wrapMode: Text.Wrap }
                        FieldCaption { text: qsTr("Notes") }
                        TextArea { id: notesEdit; width: parent.width; label: ""; labelVisible: false; placeholderText: qsTr("Notes"); enabled: editor.editingEnabled; inputMethodHints: Qt.ImhNoPredictiveText | Qt.ImhSensitiveData; onTextChanged: editor.markDirty() }
                        SectionHeader { text: qsTr("Organization") }
                        TextSwitch { id: favoriteEdit; text: qsTr("Favorite"); enabled: editor.editingEnabled; onCheckedChanged: editor.markDirty() }
                        ValueButton {
                            width: parent.width; label: qsTr("Folder"); value: editor.folderLabel(); enabled: editor.editingEnabled
                            onClicked: { editor.hideKeyboard(); editor.folderOpen = !editor.folderOpen }
                        }
                        FolderPicker {
                            width: parent.width; visible: editor.folderOpen; enabled: editor.editingEnabled
                            folders: controller.state === "connected" && editor.validDraft ? controller.folders : []
                            allowed: editor.folderOptions; selectedId: editor.folderId
                            onPicked: { editor.folderId = folderId; editor.folderOpen = false; editor.markDirty() }
                        }
                        FieldCaption { text: qsTr("Tags") }
                        Flow {
                            x: Theme.horizontalPageMargin; width: parent.width - 2*x; spacing: Theme.paddingSmall
                            Repeater {
                                model: Folders.tagItems(editor.tagOptions, editor.tagIds)
                                TagChip { maximumWidth: editFields.width - 2*Theme.horizontalPageMargin; label: modelData.label; dotColor: modelData.color; removable: true; enabled: editor.editingEnabled; onRemoveRequested: editor.toggleTag(modelData.id) }
                            }
                            BackgroundItem { width: Theme.itemSizeSmall; height: width; enabled: editor.editingEnabled; Label { anchors.centerIn: parent; text: "+"; color: Theme.highlightColor; font.pixelSize: Theme.fontSizeLarge } onClicked: { editor.hideKeyboard(); editor.tagsExpanded = !editor.tagsExpanded } }
                        }
                        Column {
                            width: parent.width; visible: editor.tagsExpanded; enabled: editor.editingEnabled
                            Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: editor.tagOptions.length === 0; text: qsTr("No tags available"); color: Theme.secondaryColor }
                            Repeater {
                                model: editor.tagOptions
                                BackgroundItem {
                                    width: parent.width; height: Theme.itemSizeSmall
                                    Rectangle { x: Theme.horizontalPageMargin; anchors.verticalCenter: parent.verticalCenter; width: Theme.paddingLarge; height: width; radius: width/2; color: Folders.validTagColor(modelData.color) ? modelData.color : Theme.secondaryColor; border.color: Theme.secondaryColor; border.width: 1 }
                                    Label { x: Theme.horizontalPageMargin + Theme.paddingLarge + Theme.paddingMedium; width: parent.width - x - Theme.horizontalPageMargin; anchors.verticalCenter: parent.verticalCenter; text: (editor.tagIds.indexOf(modelData.id) >= 0 ? "✓  " : "○  ") + modelData.label; textFormat: Text.PlainText; truncationMode: TruncationMode.Fade }
                                    onClicked: editor.toggleTag(modelData.id)
                                }
                            }
                        }
                    }
                }
                VerticalScrollDecorator {}
            }
            // Fixed viewport overlay, independent of the scroll position. Never implies success.
            Item {
                anchors.fill: parent
                visible: editor.operationBusy && controller.state === "connected"
                z: 10
                MouseArea { anchors.fill: parent }
                Column {
                    anchors.centerIn: parent
                    width: parent.width - 2*Theme.horizontalPageMargin
                    spacing: Theme.paddingLarge
                    BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: parent.parent.visible; size: BusyIndicatorSize.Large }
                    Label {
                        width: parent.width; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.Wrap
                        color: Theme.highlightColor; font.pixelSize: Theme.fontSizeLarge
                        text: editor.saving ? qsTr("Saving to Nextcloud...") : editor.refreshing ? qsTr("Refreshing vault...") : qsTr("Finishing...")
                    }
                }
            }
        }
    }
    Component {
        id: generatorPage
        Page {
            id: generator
            property var editorPage: null
            backNavigation: !editorPage
            forwardNavigation: false
            property string resumeOnLockId: editorPage ? editorPage.resumeOnLockId : ""
            property int passwordLength: 24
            property int classes: 15
            property bool excludeAmbiguous: true
            property string candidate: ""
            property bool ready: false
            property bool copied: false
            property bool generationFailed: false
            property bool preferenceError: false
            property bool preferencesDirty: false
            property bool usable: ready && status === PageStatus.Active && Qt.application.active && controller.state === "connected"
            function clearCandidate() {
                regenerateTimer.stop(); copyFeedback.stop()
                candidate = ""; copied = false; generationFailed = false
            }
            function persistPreferences() {
                if (!ready || !preferencesDirty || !Qt.application.active || controller.state !== "connected") return
                preferenceError = !controller.saveGeneratorPreferences(passwordLength, classes, excludeAmbiguous)
                preferencesDirty = preferenceError
            }
            function regenerate() {
                clearCandidate()
                if (!usable) return
                candidate = controller.generatePassword(passwordLength, classes, excludeAmbiguous)
                generationFailed = candidate.length !== passwordLength
            }
            function parametersChanged() {
                preferencesDirty = true
                clearCandidate()
                if (usable) regenerateTimer.restart()
            }
            function toggleClass(bit) {
                if (!usable) return
                var next = classes ^ bit
                if (next === 0) return
                classes = next; parametersChanged()
            }
            function cancelCandidate() {
                if (!usable || !editorPage || pageStack.busy) return
                persistPreferences(); clearCandidate(); pageStack.pop()
            }
            function acceptCandidate() {
                if (!usable || pageStack.busy || candidate.length !== passwordLength) return
                persistPreferences()
                if (editorPage) {
                    if (!editorPage.applyGeneratedPassword(candidate)) return
                    clearCandidate(); pageStack.pop()
                } else if (controller.copyDraftPassword(candidate)) {
                    copied = true; copyFeedback.restart()
                }
            }
            Component.onCompleted: {
                var prefs = controller.generatorPreferences()
                passwordLength = prefs.length; classes = prefs.classes; excludeAmbiguous = prefs.excludeAmbiguous
                ready = true
            }
            onUsableChanged: {
                if (!ready) return
                if (usable) regenerateTimer.restart()
                else { persistPreferences(); clearCandidate() }
            }
            Connections {
                target: controller
                onAboutToLock: generator.clearCandidate()
                onChanged: if (controller.state !== "connected") generator.clearCandidate()
            }
            Connections {
                target: Qt.application
                onActiveChanged: {
                    if (!Qt.application.active) generator.clearCandidate()
                }
            }
            Timer { id: regenerateTimer; interval: 120; repeat: false; onTriggered: { generator.persistPreferences(); generator.regenerate() } }
            Timer { id: copyFeedback; interval: 1500; repeat: false; onTriggered: generator.copied = false }
            ActionFlickable {
                id: generatorView
                anchors.fill: parent
                visible: controller.state === "connected" && Qt.application.active
                gestureMode: !!generator.editorPage
                gestureEnabled: gestureMode && generator.usable && !pageStack.busy && !lengthSlider.down
                acceptEnabled: generator.usable && generator.candidate.length === generator.passwordLength
                cancelEnabled: generator.usable
                onAcceptRequested: generator.acceptCandidate()
                onCancelRequested: generator.cancelCandidate()
                contentHeight: generatorContent.height + Theme.paddingLarge
                Column {
                    id: generatorContent; x: generatorView.horizontalInset; width: generatorView.width; spacing: Theme.paddingSmall
                    PageHeader { title: qsTr("Password generator"); visible: !generator.editorPage }
                    ActionHeader {
                        visible: !!generator.editorPage; title: qsTr("Password generator"); acceptText: qsTr("Use password"); cancelText: qsTr("Cancel")
                        cancelEnabled: generator.usable; acceptEnabled: generator.usable && generator.candidate.length === generator.passwordLength
                        onCancelRequested: generator.cancelCandidate()
                        onAcceptRequested: generator.acceptCandidate()
                    }
                    Rectangle {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x
                        height: Math.max(Theme.itemSizeMedium, candidateLabel.implicitHeight + 2*Theme.paddingMedium)
                        color: "transparent"; border.color: Theme.secondaryColor; radius: Theme.paddingSmall
                        Label {
                            id: candidateLabel
                            anchors.centerIn: parent; width: parent.width - 2*Theme.paddingMedium
                            text: generator.usable ? generator.candidate : ""; textFormat: Text.PlainText
                            horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WrapAnywhere
                            font.pixelSize: Theme.fontSizeLarge
                        }
                    }
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter; spacing: Theme.paddingLarge
                        IconButton { width: Theme.itemSizeSmall; height: width; icon.source: "image://theme/icon-m-refresh"; enabled: generator.usable; onClicked: { generator.persistPreferences(); generator.regenerate() } }
                        IconButton {
                            width: Theme.itemSizeSmall; height: width; icon.source: generator.copied ? "" : "image://theme/icon-s-clipboard"
                            enabled: generator.usable && generator.candidate.length === generator.passwordLength
                            Label { anchors.centerIn: parent; visible: generator.copied; text: "✓"; color: Theme.highlightColor }
                            onClicked: { generator.persistPreferences(); if (controller.copyDraftPassword(generator.candidate)) { generator.copied = true; copyFeedback.restart() } }
                        }
                    }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: generator.generationFailed; text: qsTr("Unable to generate a password. Try again."); color: Theme.highlightColor; wrapMode: Text.Wrap }
                    Slider {
                        id: lengthSlider; preventStealing: true
                        width: parent.width; minimumValue: 8; maximumValue: 128; stepSize: 1
                        label: qsTr("Length"); value: generator.passwordLength; valueText: String(Math.round(value))
                        enabled: generator.usable
                        onValueChanged: {
                            var next = Math.round(value)
                            if (generator.usable && next !== generator.passwordLength) { generator.passwordLength = next; generator.parametersChanged() }
                        }
                    }
                    Repeater {
                        model: [qsTr("Lowercase (a–z)"), qsTr("Uppercase (A–Z)"), qsTr("Numbers (0–9)"), qsTr("Special characters")]
                        TextSwitch {
                            width: parent.width; text: modelData; automaticCheck: false
                            property int bit: 1 << index
                            checked: (generator.classes & bit) !== 0
                            enabled: generator.usable && generator.classes !== bit
                            onClicked: generator.toggleClass(bit)
                        }
                    }
                    TextSwitch { width: parent.width; text: qsTr("Exclude ambiguous characters"); automaticCheck: false; description: "I, l, 1, O, 0, o"; checked: generator.excludeAmbiguous; enabled: generator.usable; onClicked: { generator.excludeAmbiguous = !generator.excludeAmbiguous; generator.parametersChanged() } }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: qsTr("Generated locally. Passwords are not saved here."); color: Theme.secondaryColor; wrapMode: Text.Wrap; font.pixelSize: Theme.fontSizeSmall }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: generator.preferenceError; text: qsTr("Unable to save generator preferences."); color: Theme.highlightColor; wrapMode: Text.Wrap }
                }
                VerticalScrollDecorator {}
            }
        }
    }
    Component {
        id: tagManagementPage
        Page {
            id: tagManagementView
            property bool tagManagement: true
            property string resumeOnLockId: ""
            SilicaListView {
                id: tagList
                anchors.fill: parent
                visible: controller.state === "connected"
                model: controller.state === "connected" && !controller.vaultBusy ? controller.tags : []
                PullDownMenu {
                    MenuItem { text: qsTr("Lock now"); onClicked: controller.lockNow() }
                    MenuItem { text: qsTr("Refresh"); enabled: !controller.vaultBusy && !appWindow.lifecycleBusy; onClicked: controller.refresh() }
                    MenuItem { text: qsTr("New tag"); enabled: controller.canWrite && !appWindow.lifecycleBusy; onClicked: appWindow.openTagEditor("") }
                }
                header: Column {
                    width: tagList.width; spacing: Theme.paddingMedium
                    PageHeader { title: qsTr("Manage tags") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: qsTr("Tap a tag to edit it, or press and hold for more actions. Deleted tags are in Trash."); wrapMode: Text.Wrap; color: Theme.secondaryColor }
                    BusyIndicator { anchors.horizontalCenter: parent.horizontalCenter; running: controller.vaultBusy || appWindow.lifecycleBusy; visible: running; size: BusyIndicatorSize.Medium }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: !!text; text: controller.displayMessage(controller.writeWarning) || controller.displayMessage(appWindow.lifecycleError) || (tagList.count === 0 && !controller.vaultBusy ? controller.displayMessage(controller.vaultMessage) : ""); textFormat: Text.PlainText; wrapMode: Text.Wrap }
                    Button { anchors.horizontalCenter: parent.horizontalCenter; visible: !!controller.writeWarning || !!appWindow.lifecycleError; text: qsTr("Dismiss"); onClicked: { appWindow.lifecycleError = ""; controller.dismissWriteWarning() } }
                }
                delegate: ListItem {
                    id: tagItem
                    width: tagList.width; contentHeight: Theme.itemSizeMedium
                    menu: tagContext
                    Component { id: tagContext; ContextMenu {
                        MenuItem { text: qsTr("Edit"); enabled: controller.canManageTag(modelData.id, "edit") && !appWindow.lifecycleBusy; onClicked: appWindow.openTagEditor(modelData.id) }
                        MenuItem { text: qsTr("Delete"); enabled: controller.canManageTag(modelData.id, "trash") && !appWindow.lifecycleBusy; onClicked: appWindow.confirmTag(modelData.id, "trash") }
                    } }
                    Rectangle { id: tagSwatch; x: Theme.horizontalPageMargin; anchors.verticalCenter: parent.verticalCenter; width: Theme.iconSizeSmall; height: width; radius: width/2; color: Folders.validTagColor(modelData.color) ? modelData.color : Theme.secondaryColor; border.color: Theme.secondaryColor; border.width: 1 }
                    Label { anchors { left: tagSwatch.right; leftMargin: Theme.paddingMedium; right: parent.right; rightMargin: Theme.horizontalPageMargin; verticalCenter: parent.verticalCenter } text: modelData.label; textFormat: Text.PlainText; truncationMode: TruncationMode.Fade }
                    onClicked: appWindow.openTagEditor(modelData.id)
                }
                VerticalScrollDecorator {}
            }
        }
    }
    Component {
        id: tagEditor
        Dialog {
            id: tagForm
            property string tagId: ""
            property string revision: ""
            property string initialLabel: ""
            property string initialColor: "#3498db"
            property string resumeOnLockId: ""
            Component.onCompleted: { tagName.text = initialLabel; tagColor.text = initialColor }
            canAccept: controller.canWrite && !appWindow.lifecycleBusy && tagName.text.trim().length > 0 && tagName.text.length <= 64 && Folders.validTagColor(tagColor.text)
            onAccepted: {
                if (!canAccept) return
                appWindow.lifecycleBusy = true
                appWindow.lifecycleError = controller.saveTag(tagId, revision, tagName.text, tagColor.text)
                if (appWindow.lifecycleError.length) appWindow.lifecycleBusy = false
            }
            Connections { target: controller; onAboutToLock: { tagName.text = ""; tagColor.text = ""; tagForm.initialLabel = ""; tagForm.initialColor = ""; tagForm.revision = "" } }
            SilicaFlickable {
                anchors.fill: parent; contentHeight: tagFields.height + Theme.paddingLarge
                visible: controller.state === "connected"
                Column {
                    id: tagFields; width: parent.width; spacing: Theme.paddingMedium
                    DialogHeader { title: tagForm.tagId ? qsTr("Edit tag") : qsTr("New tag"); acceptText: qsTr("Save"); cancelText: qsTr("Cancel") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: qsTr("Unsaved changes will be lost when the application locks."); color: Theme.secondaryColor; wrapMode: Text.Wrap }
                    TextField { id: tagName; width: parent.width; label: qsTr("Tag name"); placeholderText: qsTr("Tag name"); maximumLength: 64; EnterKey.onClicked: { focus = false; Qt.inputMethod.hide() } }
                    SectionHeader { text: qsTr("Color") }
                    Flow {
                        x: Theme.horizontalPageMargin; width: parent.width - 2*x; spacing: Theme.paddingMedium
                        Repeater {
                            model: ["#3498db", "#16a085", "#27ae60", "#f1c40f", "#e67e22", "#e74c3c", "#9b59b6", "#34495e", "#7f8c8d", "#000000", "#ffffff", "#e84393"]
                            BackgroundItem {
                                width: Theme.itemSizeSmall; height: width
                                Rectangle { anchors.centerIn: parent; width: parent.width - Theme.paddingSmall; height: width; radius: width/2; color: modelData; border.color: tagColor.text.toLowerCase() === modelData ? Theme.highlightColor : Theme.secondaryColor; border.width: tagColor.text.toLowerCase() === modelData ? 4 : 1 }
                                onClicked: { tagColor.text = modelData; tagColor.focus = false; Qt.inputMethod.hide() }
                            }
                        }
                    }
                    TextField { id: tagColor; width: parent.width; label: qsTr("Custom color (#RRGGBB)"); placeholderText: "#3498db"; errorHighlight: !Folders.validTagColor(text); EnterKey.onClicked: { focus = false; Qt.inputMethod.hide() } }
                    Rectangle { anchors.horizontalCenter: parent.horizontalCenter; width: Theme.itemSizeSmall; height: width; radius: width/2; visible: Folders.validTagColor(tagColor.text); color: visible ? tagColor.text : "transparent"; border.color: Theme.secondaryColor; border.width: 1 }
                }
                VerticalScrollDecorator {}
            }
        }
    }
    Component {
        id: tagLifecycleDialog
        Dialog {
            id: tagConfirm
            property string tagId: ""
            property string revision: ""
            property string tagLabel: ""
            property string operation: ""
            property string resumeOnLockId: ""
            canAccept: controller.canManageTag(tagId, operation) && !appWindow.lifecycleBusy && (operation !== "purge" || permanentTag.checked)
            onAccepted: if (canAccept) appWindow.runTagLifecycle(tagId, revision, operation)
            Connections { target: controller; onAboutToLock: { tagConfirm.tagLabel = ""; tagConfirm.revision = ""; permanentTag.checked = false } }
            SilicaFlickable {
                anchors.fill: parent; contentHeight: tagConfirmFields.height + Theme.paddingLarge
                visible: controller.state === "connected"
                Column {
                    id: tagConfirmFields; width: parent.width; spacing: Theme.paddingLarge
                    DialogHeader { title: operation === "restore" ? qsTr("Restore tag?") : operation === "purge" ? qsTr("Delete tag permanently?") : qsTr("Move tag to trash?"); acceptText: operation === "restore" ? qsTr("Restore") : qsTr("Delete"); cancelText: qsTr("Cancel") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: tagLabel; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; font.pixelSize: Theme.fontSizeLarge }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: operation === "restore" ? qsTr("Restore this tag and its remaining password associations.") : operation === "purge" ? qsTr("This permanently removes the tag and its associations with passwords. The passwords themselves are not deleted.") : qsTr("This moves the tag to trash. The passwords themselves remain in the vault."); wrapMode: Text.Wrap }
                    TextSwitch { id: permanentTag; visible: operation === "purge"; text: qsTr("I understand this cannot be undone") }
                }
            }
        }
    }
    Component {
        id: folderEditor
        Dialog {
            id: folderForm
            property string folderId: ""
            property string revision: ""
            property string initialLabel: ""
            property string initialParent: Folders.rootId
            property string parentId: initialParent
            property var choices: []
            property bool choosing: false
            property string resumeOnLockId: ""
            property string errorMessage: ""
            Component.onCompleted: {
                choices = Folders.parentChoices(controller.folders, folderId)
                folderName.text = initialLabel
            }
            canAccept: controller.canWrite && !appWindow.lifecycleBusy && folderName.text.trim().length > 0 && folderName.text.length <= 64
            onAccepted: {
                if (!canAccept) return
                appWindow.lifecycleBusy = true
                appWindow.lifecycleError = controller.saveFolder(folderId, revision, folderName.text, parentId)
                if (appWindow.lifecycleError.length) appWindow.lifecycleBusy = false
            }
            Connections { target: controller; onAboutToLock: { folderName.text = ""; folderForm.initialLabel = ""; folderForm.revision = ""; folderForm.choices = []; folderForm.choosing = false } }
            SilicaFlickable {
                anchors.fill: parent; contentHeight: folderFields.height + Theme.paddingLarge
                visible: controller.state === "connected"
                Column {
                    id: folderFields; width: parent.width; spacing: Theme.paddingMedium
                    DialogHeader { title: folderForm.folderId ? qsTr("Edit folder") : qsTr("New folder"); acceptText: qsTr("Save"); cancelText: qsTr("Cancel") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: qsTr("Unsaved changes will be lost when the application locks."); color: Theme.secondaryColor; wrapMode: Text.Wrap }
                    TextField { id: folderName; width: parent.width; label: qsTr("Folder name"); placeholderText: qsTr("Folder name"); maximumLength: 64; EnterKey.onClicked: { focus = false; Qt.inputMethod.hide() } }
                    ValueButton {
                        width: parent.width
                        label: qsTr("Parent folder")
                        value: {
                            for (var i = 0; i < folderForm.choices.length; ++i) {
                                if (folderForm.choices[i].id === folderForm.parentId)
                                    return folderForm.choices[i].id === Folders.rootId ? qsTr("Root folder") : folderForm.choices[i].label
                            }
                            return qsTr("Unavailable folder")
                        }
                        onClicked: {
                            folderName.focus = false
                            Qt.inputMethod.hide()
                            folderForm.choosing = !folderForm.choosing
                        }
                    }
                    FolderPicker {
                        width: parent.width; visible: folderForm.choosing; enabled: controller.canWrite && !appWindow.lifecycleBusy
                        folders: controller.state === "connected" ? controller.folders : []; allowed: folderForm.choices; selectedId: folderForm.parentId
                        onPicked: { folderForm.parentId = folderId; folderForm.choosing = false }
                    }
                }
                VerticalScrollDecorator {}
            }
        }
    }
    Component {
        id: folderLifecycleDialog
        Dialog {
            id: folderConfirm
            property string folderId: ""
            property string revision: ""
            property string folderLabel: ""
            property string operation: ""
            property int visibleFolders: 0
            property int visibleRecords: 0
            property string resumeOnLockId: ""
            canAccept: controller.canManageFolder(folderId, operation) && !appWindow.lifecycleBusy && (operation !== "purge" || permanentFolder.checked)
            onAccepted: if (canAccept) appWindow.runFolderLifecycle(folderId, revision, operation)
            Connections { target: controller; onAboutToLock: { folderConfirm.folderLabel = ""; folderConfirm.revision = ""; permanentFolder.checked = false } }
            SilicaFlickable {
                anchors.fill: parent; contentHeight: folderConfirmFields.height + Theme.paddingLarge
                visible: controller.state === "connected"
                Column {
                    id: folderConfirmFields; width: parent.width; spacing: Theme.paddingLarge
                    DialogHeader { title: operation === "restore" ? qsTr("Restore folder?") : operation === "purge" ? qsTr("Delete folder permanently?") : qsTr("Move folder to trash?"); acceptText: operation === "restore" ? qsTr("Restore") : qsTr("Delete"); cancelText: qsTr("Cancel") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: folderLabel; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; font.pixelSize: Theme.fontSizeLarge }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: operation === "restore" ? qsTr("Restore this folder and its available contents. Previously deleted items may remain in trash.") : operation === "purge" ? qsTr("This permanently deletes the folder, all nested folders, passwords and their history, including contents not shown here. This cannot be undone in the app.") : qsTr("This moves the folder to trash and hides its contents. You can restore the folder later."); wrapMode: Text.Wrap; color: operation === "purge" ? Theme.highlightColor : Theme.primaryColor }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; visible: operation === "trash"; text: qsTr("Visible contents: folders: %1, passwords: %2. Hidden or unavailable items are not counted.").arg(visibleFolders).arg(visibleRecords); wrapMode: Text.Wrap; color: Theme.secondaryColor }
                    TextSwitch { id: permanentFolder; visible: operation === "purge"; text: qsTr("I understand this cannot be undone") }
                }
            }
        }
    }
    Component {
        id: lifecycleDialog
        Dialog {
            id: confirmation
            property string recordId: ""
            property string revision: ""
            property string recordLabel: ""
            property string operation: ""
            property string resumeOnLockId: ""
            canAccept: controller.state === "connected" && controller.canWrite && controller.canManageRecord(recordId, operation) && (operation !== "purge" || permanent.checked)
            onAccepted: if (canAccept) appWindow.runLifecycle(recordId, revision, operation)
            Connections {
                target: controller
                onAboutToLock: { confirmation.recordLabel = ""; confirmation.revision = ""; permanent.checked = false }
            }
            SilicaFlickable {
                anchors.fill: parent
                contentHeight: confirmationFields.height + Theme.paddingLarge
                visible: controller.state === "connected"
                Column {
                    id: confirmationFields; width: parent.width; spacing: Theme.paddingLarge
                    DialogHeader { title: operation === "restore" ? qsTr("Restore password?") : (operation === "purge" ? qsTr("Delete permanently?") : qsTr("Move to trash?")); acceptText: operation === "restore" ? qsTr("Restore") : qsTr("Delete"); cancelText: qsTr("Cancel") }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: recordLabel; textFormat: Text.PlainText; wrapMode: Text.WrapAnywhere; font.pixelSize: Theme.fontSizeLarge }
                    Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: operation === "restore" ? qsTr("Restore this password to the vault.") : (operation === "purge" ? qsTr("This password and its history will be removed from the vault. This action cannot be undone in the app.") : qsTr("This password will be moved to the trash. You can restore it later.")); wrapMode: Text.Wrap; color: operation === "purge" ? Theme.highlightColor : Theme.primaryColor }
                    TextSwitch { id: permanent; visible: operation === "purge"; text: qsTr("I understand this cannot be undone") }
                }
            }
        }
    }
    Component {
        id: discardEditDialog
        Dialog {
            property var editorPage: null
            property string recordId: ""
            canAccept: controller.state === "connected"
            onAccepted: if (editorPage && controller.state === "connected") editorPage.cancelConfirmed()
            Column {
                width: parent.width; spacing: Theme.paddingLarge
                DialogHeader { title: qsTr("Discard changes?"); acceptText: qsTr("Discard"); cancelText: qsTr("Keep editing") }
                Label { x: Theme.horizontalPageMargin; width: parent.width - 2*x; text: qsTr("Unsaved changes will be lost."); wrapMode: Text.Wrap }
            }
        }
    }
}
