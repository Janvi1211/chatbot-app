({
    doInit: function (component, event, helper) {
        // Restore the saved theme before the rest of the chat initializes.
        var theme = localStorage.getItem("chatbotTheme") || "light";
        component.set("v.chatTheme", theme);
        helper.loadLoggedInUser(component);
        // for emojies
        helper.initEmojiPicker(component);
        helper.updateOnlineStatus(component, true);
        helper.loadUsers(component);
        helper.subscribe(component);
        helper.subscribeStatus(component);
        helper.subscribeTyping(component);
        helper.subscribeRead(component);
        helper.subscribeDelivery(component);
        helper.loadUnreadCount(component);
        var timer = window.setInterval(
            $A.getCallback(function () {
                helper.heartbeat(component);
            }),
            30000
        );
        component.set("v.heartbeatTimer", timer);
        component.set("v.loggedInUserId", sessionStorage.getItem("chatUserId"));
    },

    onDestroy: function (component, event, helper) {
        helper.removeUserMenuListeners(component);
        helper.removeOutsideClickListener(component);
        helper.unsubscribe(component);
        var timer = component.get("v.typingTimer");
        if (timer) {
            clearInterval(timer);
        }

        var heartbeatTimer = component.get("v.heartbeatTimer");
        if (heartbeatTimer) {
            clearInterval(heartbeatTimer);
        }

        if (component._resizeHandler) {
            window.removeEventListener('resize', component._resizeHandler);
        }
    },

    toggleTheme: function (component, event, helper) {
        var currentTheme = component.get("v.chatTheme") || "light";
        var nextTheme = currentTheme === "dark" ? "light" : "dark";
        component.set("v.chatTheme", nextTheme);
        localStorage.setItem("chatbotTheme", nextTheme);
        helper.closeProfileMenu(component);
    },

    toggleProfileMenu: function (component, event, helper) {
        event.stopPropagation();
        if (component.get("v.showProfileMenu")) {
            helper.closeProfileMenu(component);
        } else {
            helper.openProfileMenu(component);
        }
    },

    logout: function (component, event, helper) {
        helper.closeProfileMenu(component);
        helper.logout(component);
    },

    selectUser: function (component, event, helper) {
        helper.resetUserSearch(component);
        helper.selectUser(component, event);
    },

    handleNotificationEvt: function (component, event, helper) {
        if (event.getParam("action") !== "OPEN_CHAT") { return; }

        var userId = event.getParam("targetId");
        if (!userId) { return; }

        helper.resetUserSearch(component);

        // reuse the existing selectUser logic (drafts, unread reset, markAsRead)
        helper.selectUser(component, { currentTarget: { dataset: { id: userId } } });
        window.focus();
    },

    handleUserSearch: function (component, event, helper) {
        // fakt user-list search na events j leva
        var src = event.getSource();
        if (src && src.getLocalId && src.getLocalId() !== "userSearch") { return; }

        helper.applyUserSearch(
            component,
            event.getParam("query"),
            event.getParam("matchIds") || []
        );
    },

    confirmDeleteMessage: function (component, event, helper) {
        // now used only for "Clear Chat"
        helper.executeClearChat(component);
    },

    deleteForMe: function (component, event, helper) {
        helper.executeDeleteForMe(component);
    },

    deleteForEveryone: function (component, event, helper) {
        helper.executeDelete(component);
    },

    cancelDeleteMessage: function (component, event, helper) {
        helper.closeDeleteConfirm(component);
    },

    closeDeletePopup: function (component, event, helper) {
        helper.closeDeleteConfirm(component);
    },

    stopDeletePopupClick: function (component, event, helper) {
        event.stopPropagation();
    },

    messageInputChanged: function (component, event, helper) {
        component.set("v.message", event.target.value);
    },

    removeSelectedFile: function (component, event, helper) {
        event.stopPropagation();
        helper.removeSelectedFile(component, event);
    },

    triggerFileInput: function (component, event, helper) {
        var input = document.querySelector(".fileInputHidden");
        if (input) {
            input.accept = "";   // "add more" should accept anything
            input.click();
        }
    },

    closeImagePreview: function (component, event, helper) {
        helper.closeImagePreview(component);
    },

    closeFilePreviewModal: function (component, event, helper) {
        helper.closeFilePreviewModal(component);
    },

    selectPreviewThumb: function (component, event, helper) {
        helper.selectPreviewThumb(component, event);
    },

    fileCaptionChanged: function (component, event, helper) {
        component.set("v.fileCaption", event.target.value);
    },

    previewCaptionKeydown: function (component, event, helper) {
        if (event.key === "Enter" && !event.shiftKey) {
            event.preventDefault();
            event.stopPropagation();
            helper.sendPreviewFiles(component);
        }
    },

    sendPreviewFiles: function (component, event, helper) {
        helper.sendPreviewFiles(component);
    },

    closeAttachmentViewer: function (component, event, helper) {
        component.set("v.showAttachmentViewer", false);
        component.set("v.attachmentViewerUrl", "");
        component.set("v.attachmentViewerName", "");
        component.set("v.attachmentViewerType", "");
    },

    openCreateGroup: function (component) {
        component.set("v.showCreateGroup", true);
    },

    handleGroupEvt: function (component, event, helper) {
        var action = event.getParam("action");
        if (action === "CLOSE_CREATE") { component.set("v.showCreateGroup", false); }
        else if (action === "CLOSE_INFO") { component.set("v.showGroupInfo", false); }
        else if (action === "CREATED") {
            component.set("v.showCreateGroup", false);
            helper.loadUsers(component, event.getParam("groupId"));   // reload + open the new group
        }
        else if (action === "REFRESH") { helper.loadUsers(component); }
        else if (action === "LEFT") {
            component.set("v.showGroupInfo", false);
            helper.loadUsers(component);
        }
    },

    toggleUserMenu: function (component, event, helper) {
        event.stopPropagation();   // do not open the chat when clicking the dots
        var btn = event.currentTarget;
        var id = btn.getAttribute("data-id");
        if (component.get("v.openUserMenuId") === id) {
            helper.closeUserMenu(component);
            return;
        }
        helper.openUserMenu(component, id, btn.getBoundingClientRect());
    },

    togglePinChat: function (component, event, helper) {
        event.stopPropagation();
        var id = event.currentTarget.getAttribute("data-id");
        helper.closeUserMenu(component);
        helper.togglePinUser(component, id);
    },

    toggleMuteChat: function (component, event, helper) {
        event.stopPropagation();
        var id = event.currentTarget.getAttribute("data-id");
        helper.closeUserMenu(component);
        helper.toggleMuteUser(component, id);
    },

    clearChatFromList: function (component, event, helper) {
        event.stopPropagation();
        var id = event.currentTarget.getAttribute("data-id");
        helper.closeUserMenu(component);

        component._clearTargetId = id;               // the chat chosen from the list
        component.set("v.deleteMode", "chat");
        component.set("v.showDeleteConfirm", true);  // reuses the existing "Clear chat?" popup
    },

})