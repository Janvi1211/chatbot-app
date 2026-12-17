({

    doInit: function (component, event, helper) {
        component.set("v.quickEmojis", [
            { e: "👍", n: "Like" },
            { e: "❤️", n: "Heart" },
            { e: "😂", n: "Laugh" },
            { e: "😮", n: "Surprised" },
            { e: "😢", n: "Sad" },
            { e: "😡", n: "Angry" }
        ]);
        helper.subscribeTyping(component);
        helper.startPinPolling(component);
        helper.buildDateLabels(component);
        helper.startDayWatcher(component);
    },

    sendMsg: function (component, event, helper) {
        var selectedUser = component.get("v.selectedUser");
        if (selectedUser && selectedUser.isGroup && selectedUser.isLeft) {
            return;
        }
        helper.sendMessage(component);
    },

    startEditMessage: function (component, event, helper) {
        helper.startEditMessage(component, event);
    },

    cancelEdit: function (component, event, helper) {
        helper.cancelEdit(component);
    },

    editTextChanged: function (component, event, helper) {
        component.set("v.editText", event.target.value);
        if (component.get("v.editError")) {
            component.set("v.editError", "");
        }
    },

    editKeydown: function (component, event, helper) {
        if (component.get("v.isSavingEdit")) {
            event.preventDefault();
            return;
        }
        if (event.key === "Enter" && !event.shiftKey) {
            event.preventDefault();
            helper.saveEditMessage(component);
        } else if (event.key === "Escape") {
            helper.cancelEdit(component);
        }
    },

    cancelEditClick: function (component, event, helper) {
        if (component.get("v.isSavingEdit")) { return; }
        helper.cancelEdit(component);
    },

    saveEditClick: function (component, event, helper) {
        helper.saveEditMessage(component);
    },

    closeAllPopups: function (component, event, helper) {
        component.set("v.showChatMenu", false);
        component.set("v.showAttachMenu", false);
        component.set("v.showEmojiPicker", false);
    },

    stopAttachMenuClick: function (component, event, helper) {
        event.stopPropagation();
    },

    deleteMsg: function (component, event, helper) {
        var msgId = event.currentTarget.getAttribute("data-id");
        if (!msgId) {
            console.error("NO MESSAGE ID");
            return;
        }

        if (/^(TEMP_|T)\d+$/.test(msgId)) {
            helper.showToast("Please wait until the message is sent", "info");
            return;
        }

        var msgs = component.get("v.messages") || [];
        var msg = msgs.find(function (m) { return m.Id === msgId; });
        if (!msg) { return; }

        component.set("v.deleteMode", "single");
        component.set("v.messageToDelete", msgId);
        component.set("v.canDeleteForEveryone", helper.canDeleteForEveryone(component, msg));
        component.set("v.showDeleteConfirm", true);
    },

    messageInputChanged: function (component, event, helper) {
        component.set("v.message", event.target.value);
        if ((event.target.value || "").trim()) {
            helper.childTyping(component);
        } else {
            helper.stopTyping(component);
        }
        helper.updateMentions(component, event.target);
        helper.syncMentionMirror(component);
    },

    typing: function (component, event, helper) {

        var selectedUser = component.get("v.selectedUser");

        if (selectedUser && selectedUser.isGroup && selectedUser.isLeft) {
            event.preventDefault();
            return;
        }

        // Backspace right after a mention removes the whole mention
        if (event.key === "Backspace" && helper.deleteMentionBefore(component, event)) {
            return;
        }

        // keyboard control while the mention list is open
        if (component.get("v.showMentionList")) {
            var opts = component.get("v.mentionOptions") || [];
            var idx = component.get("v.mentionIndex");
            var n = opts.length;

            if (event.key === "ArrowDown") {
                event.preventDefault();
                component.set("v.mentionIndex", idx < 0 ? 0 : (idx + 1) % n);
                helper.scrollMentionActive(component);
                return;
            }
            if (event.key === "ArrowUp") {
                event.preventDefault();
                component.set("v.mentionIndex", idx <= 0 ? n - 1 : idx - 1);
                helper.scrollMentionActive(component);
                return;
            }
            if (event.key === "Enter" || event.key === "Tab") {
                event.preventDefault();
                if (idx >= 0 && opts[idx]) { helper.selectMention(component, opts[idx].key); }
                else { helper.closeMention(component); }
                return;
            }
            if (event.key === "Escape") {
                event.preventDefault();
                helper.closeMention(component);
                return;
            }
        }

        // existing behaviour: Enter sends the message
        if (event.keyCode === 13 || event.key === "Enter") {
            event.preventDefault();
            helper.sendMessage(component);
        }
    },

    toggleAttachMenu: function (component, event, helper) {
        event.stopPropagation();

        var current = component.get("v.showAttachMenu");
        component.set("v.showAttachMenu", !current);
        component.set("v.showChatMenu", false);
        component.set("v.showEmojiPicker", false);
    },

    stopPopupClick: function (component, event, helper) {
        event.stopPropagation();
    },

    pickPhotoVideo: function (component, event, helper) {
        component.set("v.showAttachMenu", false);
        var input = component.find("fileInput").getElement();
        input.accept = "image/*,video/*";
        input.click();
    },

    pickDocument: function (component, event, helper) {
        component.set("v.showAttachMenu", false);
        var input = component.find("fileInput").getElement();
        input.accept = ".pdf,.doc,.docx,.xlsx,.zip,.txt";
        input.click();
    },

    handleFileSelect: function (component, event, helper) {
        helper.handleFileSelect(component, event);
    },

    handleEmojiSelected: function (component, event, helper) {
        var emoji = event.getParam("emoji");
        var source = event.getParam("source");
        if (!emoji) { return; }

        // Reaction picker → react to the target message
        if (source === "reaction") {
            helper.reactToMessage(component, component.get("v.reactionTargetId"), emoji);
            component.set("v.showReactionPicker", false);
            component.set("v.reactionTargetId", null);
            return;
        }

        // Edit picker → insert into the edit textarea at the cursor
        if (source === "edit") {
            helper.insertEmojiIntoEdit(component, emoji);
            component.set("v.showEditEmojiPicker", false);
            return;
        }

        // Composer picker → append to input
        var selectedUser = component.get("v.selectedUser");
        if (selectedUser && selectedUser.isGroup && selectedUser.isLeft) {
            return;
        }

        component.set("v.message", (component.get("v.message") || "") + emoji);
        helper.childTyping(component);

        window.setTimeout($A.getCallback(function () {
            var input = component.find("messageInput");
            if (input && input.getElement()) { input.getElement().focus(); }
        }), 0);
    },

    openReactionPicker: function (component, event, helper) {
        event.stopPropagation();
        var el = event.currentTarget;
        var id = el.getAttribute("data-id");
        if (!id) { return; }

        if (/^(TEMP_|T)\d+$/.test(id)) {
            helper.showToast("Please wait until the message is sent", "info");
            return;
        }

        // anchor the picker to the hover pill
        var pill = (el.closest && el.closest(".msgPill")) || el;
        var r = pill.getBoundingClientRect();

        helper.closeMenu(component);
        component.set("v.showEmojiPicker", false);
        component.set("v.showChatMenu", false);
        component.set("v.reactionTargetId", id);
        component.set("v.reactionAnchor", { top: r.top, bottom: r.bottom, left: r.left, right: r.right });
        component.set("v.showReactionPicker", true);
    },

    openEditEmojiPicker: function (component, event, helper) {
        event.stopPropagation();
        var el = event.currentTarget;
        var r = el.getBoundingClientRect();

        helper.closeMenu(component);
        component.set("v.showEmojiPicker", false);
        component.set("v.showReactionPicker", false);
        component.set("v.showChatMenu", false);
        component.set("v.editEmojiAnchor", { top: r.top, bottom: r.bottom, left: r.left, right: r.right });
        component.set("v.showEditEmojiPicker", true);
    },

    quickReact: function (component, event, helper) {
        event.stopPropagation();
        if (component.get("v.isSelectMode")) { return; }
        var el = event.currentTarget;
        var id = el.getAttribute("data-id");
        if (!id) { return; }

        if (/^(TEMP_|T)\d+$/.test(id)) {
            helper.showToast("Please wait until the message is sent", "info");
            return;
        }
        helper.reactToMessage(component, id, el.getAttribute("data-emoji"));
    },

    toggleReactionChip: function (component, event, helper) {
        event.stopPropagation();
        if (component.get("v.isSelectMode")) { return; }
        var el = event.currentTarget;
        helper.reactToMessage(component, el.getAttribute("data-id"), el.getAttribute("data-emoji"));
    },

    handleDragOver: function (component, event, helper) {
        event.preventDefault();
        event.stopPropagation();
        if (!component.get("v.isDraggingFile")) {
            component.set("v.isDraggingFile", true);
        }
    },

    handleDragLeave: function (component, event, helper) {
        event.preventDefault();
        event.stopPropagation();
        // relatedTarget check taki inner elements par hover thay tyare flicker na thay
        if (!event.currentTarget.contains(event.relatedTarget)) {
            component.set("v.isDraggingFile", false);
        }
    },

    handleDrop: function (component, event, helper) {
        event.preventDefault();
        event.stopPropagation();
        component.set("v.isDraggingFile", false);
        helper.handleDroppedFiles(component, event);
    },

    openEditFilePicker: function (component, event, helper) {
        event.stopPropagation();

        var dropZone = event.currentTarget.parentElement;
        var input = dropZone ? dropZone.querySelector('input[type="file"]') : null;

        if (input) {
            // the synthetic click from input.click() must not reach handleMessageClick
            input.addEventListener('click', function (e) {
                e.stopPropagation();
            }, { once: true });
            input.click();
        }
    },

    handleEditFileSelect: function (component, event, helper) {
        var input = event.target;
        var files = Array.prototype.slice.call(input.files || []);
        if (!files.length) { return; }
        helper.prepareEditFiles(component, files);
        input.value = "";   // lets the same file be picked again
    },

    handleEditDragOver: function (component, event, helper) {

        event.preventDefault();
        event.stopPropagation();
        component.set("v.isEditDraggingFile", true);
        component.set("v.isDraggingFile", false);
    },

    handleEditDragLeave: function (component, event, helper) {

        event.preventDefault();
        event.stopPropagation();
        if (!event.currentTarget.contains(event.relatedTarget)) {
            component.set("v.isEditDraggingFile", false);
        }
    },

    handleEditDrop: function (component, event, helper) {
        event.preventDefault();
        event.stopPropagation();
        component.set("v.isEditDraggingFile", false);
        component.set("v.isDraggingFile", false);

        var files = Array.prototype.slice.call((event.dataTransfer && event.dataTransfer.files) || []);
        if (!files.length) { return; }
        helper.prepareEditFiles(component, files);
    },

    removeEditingAttachment: function (component, event, helper) {
        helper.removeEditingAttachment(component, event);
    },

    removeEditSelectedFile: function (component, event, helper) {
        helper.removeEditNewFile(component, event);
    },

    openTrayPreview: function (component, event) {
        var idx = parseInt(event.currentTarget.getAttribute("data-index"), 10);
        if (!isNaN(idx)) { component.set("v.trayPreviewIndex", idx); }
    },

    closeTrayPreview: function (component, event) {
        if (event) { event.stopPropagation(); }
        component.set("v.trayPreviewIndex", -1);
    },

    trayPreviewNav: function (component, event) {
        event.stopPropagation();
        var dir = parseInt(event.currentTarget.getAttribute("data-dir"), 10);
        var n = (component.get("v.selectedFiles") || []).length;
        if (!n) { return; }
        var i = (component.get("v.trayPreviewIndex") + dir + n) % n;
        component.set("v.trayPreviewIndex", i);
    },

    openFileViewer: function (component, event, helper) {
        helper.openFileViewer(component, event);
    },

    toggleChatMenu: function (component, event, helper) {

        event.stopPropagation();
        var current = component.get("v.showChatMenu");
        component.set("v.showChatMenu", !current);
        component.set("v.showAttachMenu", false);
        component.set("v.showEmojiPicker", false);
    },

    clearChat: function (component, event, helper) {
        component.set("v.showChatMenu", false);
        component.set("v.deleteMode", "chat");
        component.set("v.showDeleteConfirm", true);
    },

    startSelectMessages: function (component, event, helper) {

        event.stopPropagation();
        component.set("v.showChatMenu", false);
        component.set("v.isSelectMode", true);
        component.set("v.selectedMessageIds", []);
        helper.clearBulkMessageSelection(component);
    },

    handleMessageClick: function (component, event, helper) {

        if (event.target && event.target.closest && event.target.closest('.editBubble')) {
            return;
        }
        if (component.get("v.isSelectMode")) {
            helper.toggleBulkMessageSelection(component, event);
            return;
        }
    },

    usersChanged: function (component, event, helper) {
        helper.ensureSenderNames(component);   // presence changed -> refresh the badges
    },

    cancelSelectMessages: function (component, event, helper) {

        helper.clearBulkMessageSelection(component);

        component.set("v.selectedMessageIds", []);
        component.set("v.isSelectMode", false);
        component.set("v.selectedMessageId", null);
    },

    deleteSelectedMessages: function (component) {

        var selectedIds = component.get("v.selectedMessageIds") || [];

        if (!selectedIds.length) {
            alert("Please select at least one message.");
            return;
        }

        var loggedInUserId = sessionStorage.getItem("chatUserId");
        if (!loggedInUserId) {
            return;
        }

        var action = component.get("c.deleteMessages");
        action.setParams({
            messageIds: selectedIds,
            loggedInUserId: loggedInUserId
        });

        action.setCallback(this, function (response) {
            var state = response.getState();

            console.log("MULTIPLE DELETE STATE:", state);

            if (state === "SUCCESS") {
                var result = response.getReturnValue();
                console.log("MULTIPLE DELETE RESULT:", result);

                if (result === "SUCCESS") {
                    var messages = component.get("v.messages") || [];

                    /*
                     * REMOVE SELECTED MESSAGES
                     * completely from current chat UI
                     */
                    var updatedMessages = messages.filter(function (msg) {
                        return selectedIds.indexOf(
                            String(msg.Id)
                        ) === -1;
                    });

                    component.set("v.messages", updatedMessages);
                    component.set("v.selectedMessageIds", []);
                    component.set("v.isSelectMode", false);
                    component.set("v.selectedMessageId", null);

                    console.log("SELECTED MESSAGES REMOVED FROM CHAT");

                    var toast = $A.get("e.force:showToast");
                    if (toast) {
                        toast.setParams({
                            title: "Success",
                            message: selectedIds.length + " messag e(s) deleted",
                            type: "success",
                            mode: "dismissible"
                        });
                        toast.fire();
                    }
                } else {
                    console.error("MULTIPLE DELETE FAILED:", result);
                }
            } else {
                console.error("MULTIPLE DELETE APEX ERROR:", response.getError());
            }
        });
        $A.enqueueAction(action);
    },

    handleAttachmentClick: function (component, event, helper) {
        console.log("========== ATTACHMENT CLICK ==========");
        // BULK SELECT MODE
        if (component.get("v.isSelectMode")) {
            event.preventDefault();
            event.stopPropagation();
            console.log("SELECT MODE - selecting attachment");
            helper.toggleBulkMessageSelection(component, event);
            return;
        }
        // NORMAL MODE
        helper.openAttachmentNormally(component, event);
    },

    handleAttachmentClick: function (component, event, helper) {

        event.preventDefault();
        event.stopPropagation();
        console.log("ATTACHMENT CLICKED");

        // Select Messages mode
        if (component.get("v.isSelectMode")) {
            helper.toggleBulkMessageSelection(component, event);
            return;
        }

        // Normal mode → Salesforce standard preview
        helper.openAttachmentPreview(component, event);
    },

    toggleMessageCheckbox: function (component, event, helper) {

        event.stopPropagation();
        var checkbox = event.currentTarget;
        var messageId = String(checkbox.getAttribute("data-id"));
        if (!messageId) {
            return;
        }

        var selectedIds = component.get("v.selectedMessageIds") || [];
        var index = selectedIds.indexOf(messageId);
        if (index === -1) {
            // SELECT
            selectedIds.push(messageId);
            checkbox.classList.add("checked");
        } else {
            // UNSELECT
            selectedIds.splice(index, 1);
            checkbox.classList.remove("checked");
        }
        component.set("v.selectedMessageIds", selectedIds);
    },

    stopCheckboxClick: function (component, event, helper) {
        event.stopPropagation();
    },

    toggleMsgMenu: function (component, event, helper) {
        event.stopPropagation();
        var el = event.currentTarget || event.target;
        var id = el.getAttribute("data-id");
        var current = component.get("v.openMenuMessageId");
        component.set("v.openMenuMessageId", current === id ? "" : id);
    },

    closeMsgMenu: function (component, event, helper) {
        if (event) { event.stopPropagation(); }
        component.set("v.openMenuMessageId", "");
    },

    toggleMsgMenu: function (component, event, helper) {
        event.stopPropagation();
        var el = event.currentTarget || event.target;
        var id = el.getAttribute("data-id");
        if (component.get("v.openMenuMessageId") === id) {
            helper.closeMenu(component);
        } else {
            helper.openMenu(component, id);
        }
    },

    closeMsgMenu: function (component, event, helper) {
        if (event) { event.stopPropagation(); }
        helper.closeMenu(component);
    },

    copyMessage: function (component, event, helper) {
        console.log("COPY 1: clicked");
        var id = event.currentTarget.getAttribute("data-id");
        console.log("COPY 2: id =", id);
        var msgs = component.get("v.messages") || [];
        var msg = msgs.find(function (m) { return m.Id === id; });
        console.log("COPY 3: msg found =", !!msg, msg ? JSON.stringify({
            type: msg.Message_Type__c, doc: msg.Attachment_Id__c, text: msg.Message__c
        }) : "none");
        if (!msg) { return; }
        helper.copyMessageContent(component, msg);
    },

    openForward: function (component, event, helper) {
        var id = event.currentTarget.getAttribute("data-id");
        console.log("FORWARD 1: openForward clicked, id =", id);
        var msgs = component.get("v.messages") || [];
        var msg = msgs.find(function (m) { return m.Id === id; });
        if (!msg) { return; }
        if (String(id).indexOf("TEMP_") === 0) {
            helper.showToast("Please wait until the message is sent", "info");
            return;
        }

        var me = sessionStorage.getItem("chatUserId");
        var users = (component.get("v.users") || []).filter(function (u) { return u.Id !== me && !u.isGroup; });
        var preview = helper.messagePreview(msg);

        component.set("v.forwardMessageId", id);
        component.set("v.forwardPreview", preview);
        component.set("v.forwardAllUsers", users);
        component.set("v.forwardUsers", users);
        console.log("FORWARD 2: modal opening, users =", (component.get("v.users") || []).length,
            "forwardUsers =", users.length);
        component.set("v.showForwardModal", true);
    },

    closeForward: function (component) {
        component.set("v.showForwardModal", false);
        component.set("v.forwardMessageId", null);
    },

    stopForwardClick: function (component, event) {
        event.stopPropagation();
    },

    forwardSearchChanged: function (component, event) {
        var term = (event.target.value || "").toLowerCase();
        var me = sessionStorage.getItem("chatUserId");
        var users = (component.get("v.users") || []).filter(function (u) {
            return u.Id !== me && (u.Full_Name__c || "").toLowerCase().indexOf(term) !== -1;
        });
        component.set("v.forwardUsers", users);
    },

    forwardToUser: function (component, event, helper) {
        var receiverId = event.currentTarget.getAttribute("data-uid");
        var messageId = component.get("v.forwardMessageId");
        var senderId = sessionStorage.getItem("chatUserId");
        console.log("FORWARD 3:", JSON.stringify({ receiverId: receiverId, messageId: messageId, senderId: senderId }));
        if (!receiverId || !messageId || !senderId) { return; }

        component.set("v.showForwardModal", false);

        var msgs0 = component.get("v.messages") || [];
        var orig = msgs0.find(function (m) { return m.Id === messageId; }) || {};
        var isPlainText = (!orig.Message_Type__c || orig.Message_Type__c === 'Text') && !orig.Attachment_Id__c;
        var tempId = "TEMP_" + Date.now();

        var action;
        if (isPlainText) {
            action = component.get("c.sendMessage");
            action.setParams({ senderId: senderId, receiverId: receiverId, message: orig.Message__c, tempId: tempId });
        } else {
            action = component.get("c.forwardMessage");
            action.setParams({ senderId: senderId, receiverId: receiverId, messageId: messageId, tempId: tempId });
        }
        console.log("FORWARD 4: calling", isPlainText ? "sendMessage" : "forwardMessage", "type =", orig.Message_Type__c);

        action.setCallback(this, function (response) {
            var raw = response.getReturnValue();
            console.log("FORWARD 5: state =", response.getState(), "return =", raw);
            if (response.getState() !== "SUCCESS") {
                var errs = response.getError();
                console.error("FORWARD ERROR:", JSON.stringify(errs));
                var txt = (errs && errs[0] && errs[0].message) ? errs[0].message : "Unknown error";
                helper.showToast("Could not forward message: " + txt, "error");
                return;
            }
            raw = raw || "";
            if (raw === "NOT_FOUND" || raw === "NOT_ALLOWED" || raw === "DELETED") {
                helper.showToast("Could not forward this message (" + raw + ")", "error");
                return;
            }
            helper.showToast("Message forwarded", "success");
            helper.moveUserToTop(component, receiverId);
        });
        $A.enqueueAction(action);
    },

    handlePaste: function (component, event, helper) {
        var cd = event.clipboardData;
        if (!cd) { return; }
        var items = cd.items || [];

        var text = (cd.getData("text/plain") || "").trim();

        // 1) Copied from a chat message: re-attach ALL files (and the caption)
        var linkRe = /\/sfc\/servlet\.shepherd\/document\/download\/([a-zA-Z0-9]{15,18})/g;
        var docIds = [];
        var m;
        while ((m = linkRe.exec(text)) !== null) {
            if (docIds.indexOf(m[1]) === -1) { docIds.push(m[1]); }
        }
        if (docIds.length) {
            event.preventDefault();
            helper.pasteFilesFromLinks(component, docIds, helper.stripAttachmentLines(text));
            return;
        }

        // 2) Pasted image(s), for example a screenshot
        var files = [];
        for (var i = 0; i < items.length; i++) {
            if (items[i].kind === "file" && items[i].type.indexOf("image/") === 0) {
                var f = items[i].getAsFile();
                if (f) { files.push(f); }
            }
        }
        if (files.length) {
            event.preventDefault();
            helper.processFiles(component, files);
            return;
        }
    },

    removeTrayFile: function (component, event, helper) {
        event.stopPropagation();
        helper.removeTrayFile(component, event);
    },

    handleChatScroll: function (component, event, helper) {
        var el = event.currentTarget;
        if (!el) { return; }
        var distanceFromBottom = el.scrollHeight - el.scrollTop - el.clientHeight;
        var show = distanceFromBottom > 150;
        if (show !== component.get("v.showScrollDown")) {
            component.set("v.showScrollDown", show);
        }
    },

    scrollToBottom: function (component, event, helper) {
        helper.scrollToBottom(component);
    },

    togglePinMessage: function (component, event, helper) {
        var el = event.currentTarget || event.target;
        var id = el ? el.getAttribute("data-id") : null;
        console.log("PIN clicked, id =", id);
        helper.togglePin(component, id);
    },

    unpinFromBar: function (component, event, helper) {
        event.stopPropagation();
        helper.togglePin(component, event.currentTarget.getAttribute("data-id"));
    },

    jumpToPinned: function (component, event, helper) {
        helper.jumpToPinned(component);
    },

    refreshPinned: function (component, event, helper) {
        helper.refreshPinned(component);
    },

    messagesChanged: function (component, event, helper) {
        var msgs = component.get("v.messages") || [];
        var needs = msgs.some(function (m) {
            return !m.isUploading && !m.attachments && (m.Attachment_Id__c || m.Extra_Attachments__c);
        });
        if (needs) {
            helper.enrichAttachments(msgs);
            component.set("v.messages", msgs.slice());
            return;
        }
        helper.ensureReplyInfo(component);
        helper.ensureMentionParts(component);
        helper.ensureSenderNames(component);
        helper.buildDateLabels(component);

        if (component.get("v.showMessageSearch")) {
            helper.clearSearchHighlight(component);
            helper.reapplySearchHighlight(component);
        }

        window.setTimeout($A.getCallback(function () {
            helper.markOverflow(component);
        }), 50);
    },

    openMessageSearch: function (component, event, helper) {
        event.stopPropagation();
        component.set("v.showChatMenu", false);
        helper.openMessageSearch(component);
    },

    handleSearchEvent: function (component, event, helper) {
        var src = event.getSource();
        var sourceId = (src && src.getLocalId) ? src.getLocalId() : null;

        // Forward popup no search
        if (sourceId === "forwardSearch") {
            helper.applyForwardSearch(
                component,
                event.getParam("query"),
                event.getParam("matchIds") || []
            );
            return;
        }

        // Message search
        var action = event.getParam("action");

        if (action === "CLOSE") {
            helper.closeMessageSearch(component);
            return;
        }

        helper.applySearchHighlight(component, {
            query: event.getParam("query"),
            caseSensitive: event.getParam("caseSensitive"),
            matchIds: event.getParam("matchIds") || [],
            activeId: event.getParam("activeId"),
            scroll: action === "SEARCH" || action === "NAVIGATE"
        });
    },

    selectedUserChanged: function (component, event, helper) {
        helper.closeMention(component);
        helper.loadGroupMembers(component);
        var cu = component.get("v.selectedUser");

        if (cu && cu.isGroup && cu.isLeft) {
            helper.stopTyping(component);
            helper.clearTray(component);

            component.set("v.message", "");
            component.set("v.replyTo", null);
            component.set("v.showEmojiPicker", false);
            component.set("v.showAttachMenu", false);
            component.set("v.showMentionList", false);
            component.set("v.showMessageInfo", false);
        }

        var cid = cu ? cu.Id : null;
        if (component._replyUserId !== cid) {
            component._replyUserId = cid;
            component.set("v.replyTo", null);
            component.set("v.showMessageInfo", false);   // chat badle to panel band
            helper.clearTray(component);
        }

        if (!component.get("v.showMessageSearch")) { return; }
        if (!cu || cu.Id !== component._searchUserId) {
            helper.closeMessageSearch(component);
        }
    },

    startReply: function (component, event, helper) {
        var id = event.currentTarget.getAttribute("data-id");
        if (/^(TEMP_|T)\d+$/.test(id)) {
            helper.showToast("Please wait until the message is sent", "info");
            return;
        }
        var msgs = component.get("v.messages") || [];
        var msg = msgs.find(function (m) { return m.Id === id; });
        if (!msg) { return; }

        var me = sessionStorage.getItem("chatUserId");
        var user = component.get("v.selectedUser");
        var name = String(msg.Sender__c) === String(me) ? "You" : helper.nameOfUser(component, msg.Sender__c);

        var text = helper.messagePreview(msg) || "";
        if (text.length > 120) { text = text.substring(0, 120) + "…"; }

        var timeIso = null;
        var raw = msg.Sent_Time__c || msg.CreatedDate || null;
        if (raw) {
            var td = new Date(/^\d+$/.test(String(raw)) ? Number(raw) : raw);
            if (!isNaN(td.getTime())) { timeIso = td.toISOString(); }
        }

        component.set("v.replyTo", { id: id, name: name, text: text, time: timeIso });
        helper.closeMenu(component);

        window.setTimeout($A.getCallback(function () {
            var input = component.find("messageInput");
            if (input && input.getElement()) { input.getElement().focus(); }
        }), 0);
    },

    cancelReply: function (component) {
        component.set("v.replyTo", null);
    },

    jumpToReplied: function (component, event, helper) {
        event.stopPropagation();
        var id = event.currentTarget.getAttribute("data-replyid");
        var root = component.getElement();
        var row = (root && id) ? root.querySelector('[data-rowid="' + id + '"]') : null;
        if (!row) {
            helper.showToast("Original message is not in this chat", "info");
            return;
        }
        row.scrollIntoView({ behavior: "smooth", block: "center" });
        row.classList.add("pinFlash");
        window.setTimeout(function () { row.classList.remove("pinFlash"); }, 1600);
    },

    openGroupInfo: function (component) {
        var u = component.get("v.selectedUser");
        if (u && u.isGroup && !u.isLeft) { component.set("v.showGroupInfo", true); }
    },

    receiptsChanged: function (component, event, helper) {
        helper.applyTicks(component);
        helper.refreshMessageInfo(component);
    },

    pickMention: function (component, event, helper) {
        event.preventDefault();    // keeps focus in the input
        helper.selectMention(component, event.currentTarget.getAttribute("data-key"));
    },

    closeMention: function (component, event, helper) {
        helper.closeMention(component);
    },

    syncMirror: function (component, event, helper) {
        helper.syncMentionMirror(component);
    },

    messageChanged: function (component, event, helper) {
        window.setTimeout($A.getCallback(function () {
            helper.syncMentionMirror(component);
        }), 0);
    },

    openMessageInfo: function (component, event, helper) {
        var id = event.currentTarget.getAttribute("data-id");
        if (!id) { return; }
        if (/^(TEMP_|T)\d+$/.test(id)) {
            helper.showToast("Please wait until the message is sent", "info");
            return;
        }
        helper.closeMenu(component);
        component.set("v.infoMessageId", id);
        component.set("v.showMessageInfo", true);
    },

    onDestroy: function (component) {
        if (component._ro) { component._ro.disconnect(); component._ro = null; }
        window.clearTimeout(component._roTimer);
    },

    expandMessage: function (component, event) {
        event.stopPropagation();
        var id = event.currentTarget.getAttribute("data-id");
        component.set("v.messages", (component.get("v.messages") || []).map(function (m) {
            return m.Id === id ? Object.assign({}, m, { expanded: true }) : m;
        }));
    },

    openHeaderInfo: function (component) {
        var u = component.get("v.selectedUser");
        if (!u) { return; }
        if (u.isGroup) {
            if (!u.isLeft) { component.set("v.showGroupInfo", true); }
            return;
        }
        component.find("profile").openProfile(u, component.get("v.messages"));
    },

    openMyProfile: function (component, event) {
        event.stopPropagation();
        component.set("v.showChatMenu", false);
        component.find("profile").openMyProfile();
    },

    handleProfileChanged: function (component, event) {
        var id = event.getParam("userId");
        var patch = {
            Profile_Photo_Id__c: event.getParam("photoId") || null,
            About__c: event.getParam("about") || null,
            Status_Type__c: event.getParam("statusType") || null
        };

        var users = (component.get("v.users") || []).map(function (u) {
            return (u.Id === id && !u.isGroup) ? Object.assign({}, u, patch) : u;
        });
        component.set("v.users", users);

        var sel = component.get("v.selectedUser");
        if (sel && !sel.isGroup && sel.Id === id) {
            component.set("v.selectedUser", Object.assign({}, sel, patch));
        }
    },
})