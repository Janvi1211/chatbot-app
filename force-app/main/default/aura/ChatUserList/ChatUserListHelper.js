({
    loadUsers: function (component, selectId) {
        var self = this;
        var me = sessionStorage.getItem("chatUserId");
        var action = component.get("c.getUsers");
        action.setParams({ loggedInUserId: me });
        action.setCallback(this, function (response) {
            if (response.getState() !== "SUCCESS") { return; }
            var users = response.getReturnValue();

            var gAction = component.get("c.getMyGroups");
            gAction.setParams({ userId: me });
            gAction.setCallback(self, function (gr) {
                var groups = gr.getState() === "SUCCESS" ? (gr.getReturnValue() || []) : [];
                var all = groups.concat(users);

                var tAction = component.get("c.getLastMessageTimes");
                tAction.setParams({
                    userId: me,
                    groupIds: groups.map(function (g) { return g.Id; })
                });
                tAction.setCallback(self, function (tr) {
                    var times = tr.getState() === "SUCCESS" ? (tr.getReturnValue() || {}) : {};
                    all = self.sortByLastMessage(all, times);
                    // Refresh selected group with latest isLeft value
                    var selected = component.get("v.selectedUser");

                    if (selected && selected.isGroup) {
                        var refreshedGroup = all.find(function (u) {
                            return u.Id === selected.Id;
                        });

                        if (refreshedGroup) {
                            component.set("v.selectedUser", refreshedGroup);
                        }
                    }
                    self.loadUnreadCounts(component, all, selectId);
                });
                $A.enqueueAction(tAction);
            });
            $A.enqueueAction(gAction);
        });
        $A.enqueueAction(action);
    },

    loadLoggedInUser: function (component) {
        component.set(
            "v.loggedInUserName",
            sessionStorage.getItem("chatUserName")
        );
    },

    loadUnreadCounts: function (component, users, selectId) {
        var self = this;
        var action = component.get("c.getUnreadCountsBySender");
        action.setParams({ userId: sessionStorage.getItem("chatUserId") });
        action.setCallback(this, function (response) {
            var unreadMap = response.getState() === "SUCCESS" ? (response.getReturnValue() || {}) : {};
            users.forEach(function (user) {
                if (!user.isGroup) { user.unreadCount = unreadMap[user.Id] || 0; }   // groups: server-computed
                user.Initials = user.isUnnamed ? "G" : self.initialsOf(user.Full_Name__c);
            });
            users = self.applyPinnedOrder(component, users);
            component.set("v.users", users);
            self.afterUsersLoaded(component, users, selectId);
        });
        $A.enqueueAction(action);
    },

    initialsOf: function (name) {
        var parts = (name || "").trim().split(" ");
        var out = "";
        for (var i = 0; i < parts.length && i < 2; i++) { out += parts[i].charAt(0).toUpperCase(); }
        return out;
    },

    // keeps the open group's header (name / member count) fresh, closes it if I'm no longer a member
    afterUsersLoaded: function (component, users, selectId) {

        this.markAllGroupsDelivered(component, users);

        var sel = component.get("v.selectedUser");
        if (sel && sel.isGroup) {
            var fresh = null;
            users.forEach(function (u) { if (u.Id === sel.Id) { fresh = u; } });
            if (fresh) {
                fresh.unreadCount = 0;
                component.set("v.selectedUser", fresh);
            } else {
                component.set("v.selectedUser", null);
                component.set("v.showGroupInfo", false);
                component.set("v.messages", []);
            }
        }
        if (selectId) { this.selectUser(component, { currentTarget: { dataset: { id: selectId } } }); }
    },

    selectUser: function (component, event) {
        var userId = event.currentTarget.dataset.id;
        var host = component.find("notifHost");
        if (host) { host.dismissByKey(userId); }
        var users = component.get("v.users");

        var drafts = component._drafts || (component._drafts = {});
        var prevUser = component.get("v.selectedUser");
        var loggedInUserId = sessionStorage.getItem("chatUserId");

        var target = null;
        for (var i = 0; i < users.length; i++) {
            if (users[i].Id === userId) { target = users[i]; break; }
        }
        if (!target) { return; }

        if (prevUser && prevUser.Id && prevUser.Id !== userId) {
            drafts[prevUser.Id] = component.get("v.message") || "";

            var timer = component.get("v.typingTimer");
            if (timer) {
                window.clearTimeout(timer);
                component.set("v.typingTimer", null);
            }

            if (!prevUser.isGroup) {   // no typing events for groups
                var typingAction = component.get("c.sendTypingEvent");
                typingAction.setParams({ senderId: loggedInUserId, receiverId: prevUser.Id, typing: false });
                $A.enqueueAction(typingAction);
            }
            component.set("v.typingText", "");
        }

        component.set("v.selectedUser", target);
        component.set("v.selectedUserInitials",
            target.Initials || this.initialsOf(target.Full_Name__c));
        component.set("v.message", drafts[userId] || "");
        target.unreadCount = 0;
        component.set("v.users", users);
        this.loadMessages(component);
        component.set("v.groupReceipts", null);
        this.loadGroupReceipts(component);

        var action;
        if (target.isGroup) {
            if (!target.isLeft) {
                action = component.get("c.markGroupRead");
                action.setParams({ groupId: userId, userId: loggedInUserId });
            }
        } else {
            action = component.get("c.markMessagesAsRead");
            action.setParams({ loggedInUserId: loggedInUserId, selectedUserId: userId });
        }

        if (action) {
            action.setCallback(this, function (response) {
                if (response.getState() !== "SUCCESS") { console.log(response.getError()); }
            });
            $A.enqueueAction(action);
        }
    },

    openProfileMenu: function (component) {
        component.set("v.showProfileMenu", true);
        this.listenProfileOutside(component);
    },

    closeProfileMenu: function (component) {
        this.removeOutsideClickListener(component);
        if (component.isValid()) {
            component.set("v.showProfileMenu", false);
        }
    },

    // Document par click / Esc sambhale chhe, menu band thay tyare kadhi nakhe chhe
    listenProfileOutside: function (component) {
        var self = this;
        this.removeOutsideClickListener(component);

        var onClick = $A.getCallback(function (e) {
            if (!component.isValid()) { return; }
            var t = e.target;
            // profile button / menu ni andar no click -> pota na handler par chhodo
            if (t && t.closest && t.closest(".profileMenuWrap")) { return; }
            self.closeProfileMenu(component);
        });

        var onKey = $A.getCallback(function (e) {
            if (e.key === "Escape" && component.isValid()) {
                self.closeProfileMenu(component);
            }
        });

        component._profileOutsideHandler = onClick;
        component._profileKeyHandler = onKey;
        document.addEventListener("click", onClick, true);
        document.addEventListener("keydown", onKey, true);
    },

    removeOutsideClickListener: function (component) {
        if (component._profileOutsideHandler) {
            document.removeEventListener("click", component._profileOutsideHandler, true);
            component._profileOutsideHandler = null;
        }
        if (component._profileKeyHandler) {
            document.removeEventListener("keydown", component._profileKeyHandler, true);
            component._profileKeyHandler = null;
        }
    },

    logout: function (component) {

        var userId = sessionStorage.getItem("chatUserId");

        var timer = component.get("v.heartbeatTimer");
        if (timer) {
            clearInterval(timer);
        }

        var finish = function () {
            sessionStorage.removeItem("chatLoggedIn");
            sessionStorage.removeItem("chatUserId");
            sessionStorage.removeItem("chatUserName");
            window.location.reload();
        };

        // Offline status save thaya pachhi j reload
        var action = component.get("c.updateOnlineStatus");
        action.setParams({ userId: userId, status: false });
        action.setCallback(this, function () {
            finish();
        });
        $A.enqueueAction(action);
    },

    loadMessages: function (component) {
        var sel = component.get("v.selectedUser");
        if (!sel) { return; }
        var me = sessionStorage.getItem("chatUserId");

        var action;
        if (sel.isGroup) {
            action = component.get("c.getGroupMessages");
            action.setParams({ groupId: sel.Id, userId: me });
        } else {
            action = component.get("c.getMessages");
            action.setParams({ loggedInUserId: me, selectedUserId: sel.Id });
        }

        action.setCallback(this, function (response) {
            if (response.getState() == "SUCCESS") {
                var messages = response.getReturnValue();
                this.enrichAttachments(messages);
                this.enrichReactions(component, messages);
                component.set("v.messages", messages);
                this.scrollChatToBottom(component);
            }
        }.bind(this));
        $A.enqueueAction(action);
    },

    scrollChatToBottom: function (component) {
        // Retry a few times so late-loading images/videos don't leave us above the bottom
        var delays = [0, 80, 250, 600, 1200];
        delays.forEach(function (delay) {
            window.setTimeout($A.getCallback(function () {
                if (!component.isValid()) { return; }
                var root = component.getElement();
                var el = root ? root.querySelector(".chatBody") : null;
                if (!el) { return; }

                // Instant jump (CSS has scroll-behavior: smooth)
                el.style.scrollBehavior = "auto";
                el.scrollTop = el.scrollHeight;
                el.style.scrollBehavior = "";
            }), delay);
        });
    },

    updateOnlineStatus: function (component, status) {

        var action = component.get("c.updateOnlineStatus");
        action.setParams({
            userId: sessionStorage.getItem("chatUserId"),
            status: status
        });
        $A.enqueueAction(action);
    },

    loadUnreadCount: function (component) {

        var action = component.get("c.getUnreadCount");
        action.setParams({
            userId: sessionStorage.getItem("chatUserId")
        });

        action.setCallback(this, function (response) {
            if (response.getState() == "SUCCESS") {
                component.set("v.unreadCount", response.getReturnValue());
            }
        });
        $A.enqueueAction(action);
    },

    subscribe: function (component) {

        var empApi = component.find("empApi");
        var channel = component.get("v.channel");

        empApi.subscribe(channel, -1, $A.getCallback(function (eventReceived) {

            var payload = eventReceived.data.payload;

            var loggedInUser = sessionStorage.getItem("chatUserId");
            var selectedUser = component.get("v.selectedUser");
            var users = component.get("v.users") || [];
            var messages = component.get("v.messages") || [];

            var eventType = payload.Event_Type__c;

            // GROUP EVENTS (same Chat_Message_Event__e, Event_Type__c = G + type)
            if (eventType && eventType.charAt(0) === "G") {
                if (eventType === "GINFO") {
                    this.refreshGroups(component, payload);
                    return;
                }
                if (eventType === "GRECEIPT") {
                    if (payload.Sender_Id__c !== loggedInUser) {
                        this.scheduleReceipts(component, payload.Conversation_Id__c);
                    }
                    return;
                }
                var gid = payload.Conversation_Id__c;

                var knownGroup = users.some(function (u) {
                    return u.isGroup && u.Id === gid;
                });
                if (!knownGroup) {
                    return;
                }
                var groupRecord = users.find(function (u) {
                    return u.isGroup && u.Id === gid;
                });
                // Left groups: allow GINFO refresh only
                if (groupRecord && groupRecord.isLeft &&
                    eventType !== "GINFO") {
                    return;
                }

                if (eventType === "GNEW" && payload.Sender_Id__c !== loggedInUser) {
                    this.handleGroupMessage(component, payload);
                    return;
                }
                // falls into the existing EDIT/DELETE/REACTION/own-echo branches
                payload = this.groupEventToLocal(payload);
                eventType = payload.Event_Type__c;
            }

            // REACTION
            if (eventType === "REACTION") {
                if (payload.Sender_Id__c === loggedInUser) { return; }      // my own, already applied
                if (payload.Receiver_Id__c !== loggedInUser) { return; }    // not for me
                this.applyReactionToggle(
                    component,
                    payload.Chat_Room_Id__c,
                    payload.Message__c,        // emoji
                    payload.Sender_Id__c       // reactor
                );
                return;
            }

            // EDIT MESSAGE
            if (eventType === "EDIT") {
                if (payload.Sender_Id__c === loggedInUser) { return; }
                if (payload.Receiver_Id__c !== loggedInUser) { return; }

                var editMsgs = component.get("v.messages") || [];
                for (var e = 0; e < editMsgs.length; e++) {
                    if (editMsgs[e].Id === payload.Chat_Room_Id__c) {
                        var em = Object.assign({}, editMsgs[e]);
                        em.Message__c = payload.Message__c;
                        em.Is_Edited__c = true;
                        em.Message_Type__c = payload.Message_Type__c || 'Text';
                        em.Attachment_Id__c = payload.Attachment_Id__c || null;
                        em.Attachment_Name__c = payload.Attachment_Name__c || null;
                        em.File_Size__c = payload.File_Size__c || null;
                        em.Extra_Attachments__c = payload.Extra_Attachments__c || null;
                        this.applyAttachmentList(em, this.extractAttachmentList(em));
                        editMsgs[e] = em;
                        break;
                    }
                }
                component.set("v.messages", editMsgs);
                return;
            }

            // DELETE MESSAGE
            if (eventType === "DELETE") {

                // Only receiver should process this event
                if (payload.Receiver_Id__c !== loggedInUser) {
                    console.log("DELETE EVENT NOT FOR THIS USER");
                    return;
                }

                var self = this;   // `this` is not the helper inside map()
                var deletedId = String(payload.Chat_Room_Id__c);
                var currentMessages = component.get("v.messages") || [];

                var updatedMessages = currentMessages.map(function (msg) {
                    if (String(msg.Id) !== deletedId) { return msg; }

                    var deletedMsg = Object.assign({}, msg);
                    deletedMsg.Is_Deleted__c = true;
                    deletedMsg.Message__c = null;
                    deletedMsg.Attachment_Id__c = null;
                    deletedMsg.Attachment_Name__c = null;
                    deletedMsg.File_Size__c = null;
                    deletedMsg.Extra_Attachments__c = null;
                    deletedMsg.Reactions__c = null;
                    deletedMsg.reactionList = [];
                    deletedMsg.Is_Pinned__c = false;
                    deletedMsg.Pinned_Time__c = null;
                    self.applyAttachmentList(deletedMsg, []);
                    return deletedMsg;
                });

                component.set("v.messages", updatedMessages);
                return;
            }

            // EVENT FOR SENDER (MY OWN MESSAGE)
            if (payload.Sender_Id__c === loggedInUser) {
                for (var i = 0; i < messages.length; i++) {
                    if (messages[i].Id === payload.Temp_Id__c) {
                        messages[i].Id = payload.Chat_Room_Id__c;
                        messages[i].Delivered__c = payload.Delivered__c;
                        messages[i].Sent_Time__c = payload.Sent_Time__c;
                        messages[i].isUploading = false;

                        if (payload.Attachment_Id__c) {
                            messages[i].Message_Type__c = payload.Message_Type__c;
                            messages[i].Attachment_Id__c = payload.Attachment_Id__c;
                            messages[i].Attachment_Name__c = payload.Attachment_Name__c;
                            messages[i].File_Size__c = payload.File_Size__c;
                            messages[i].Extra_Attachments__c = payload.Extra_Attachments__c || null;
                            this.applyAttachmentList(messages[i], this.extractAttachmentList(payload));
                        }
                        component.set("v.messages", messages);
                        break;
                    }
                }
                this.moveUserToTop(component, payload.Receiver_Id__c);
                return;
            }

            // IGNORE EVENTS NOT FOR ME
            if (payload.Receiver_Id__c !== loggedInUser) {
                return;
            }

            // Move sender to top (WhatsApp behavior)
            this.moveUserToTop(component, payload.Sender_Id__c);

            //  NO CHAT OPEN
            if (!selectedUser) {
                for (var i = 0; i < users.length; i++) {
                    if (users[i].Id === payload.Sender_Id__c) {
                        users[i].unreadCount =
                            (users[i].unreadCount || 0) + 1;
                        break;
                    }
                }
                component.set("v.users", users);
                this.notifyIncoming(component, payload);
                return;
            }

            // CHAT WITH SAME USER OPEN
            if (selectedUser.Id === payload.Sender_Id__c) {
                // Prevent duplicate message
                var exists = false;
                for (var j = 0; j < messages.length; j++) {
                    if (messages[j].Id === payload.Chat_Room_Id__c) {
                        exists = true;
                        break;
                    }
                }

                if (!exists) {
                    var incoming = {
                        Id: payload.Chat_Room_Id__c,
                        Sender__c: payload.Sender_Id__c,
                        Receiver__c: payload.Receiver_Id__c,
                        Message__c: payload.Message__c,
                        Message_Type__c: payload.Message_Type__c,
                        Attachment_Id__c: payload.Attachment_Id__c,
                        Attachment_Name__c: payload.Attachment_Name__c,
                        File_Size__c: payload.File_Size__c,
                        Extra_Attachments__c: payload.Extra_Attachments__c || null,
                        CreatedDate: payload.Sent_Time__c,
                        Sent_Time__c: payload.Sent_Time__c,
                        Delivered__c: payload.Delivered__c,
                        Is_Read__c: false,
                        Is_Edited__c: false,
                        Is_Deleted__c: false,
                        Reply_Data__c: payload.Reply_Data__c || null
                    };
                    this.applyAttachmentList(incoming, this.extractAttachmentList(incoming));
                    messages.push(incoming);
                    component.set("v.messages", messages);
                }

                // unread = 0
                for (var k = 0; k < users.length; k++) {
                    if (users[k].Id === payload.Sender_Id__c) {
                        users[k].unreadCount = 0;
                        break;
                    }
                }
                component.set("v.users", users);

                // Delivered
                this.markDelivered(component, payload.Sender_Id__c);

                // Read
                var action = component.get("c.markMessagesAsRead");
                action.setParams({
                    loggedInUserId: loggedInUser,
                    selectedUserId: selectedUser.Id
                });
                $A.enqueueAction(action);

                // Chat is open but the tab is in background -> still notify   
                if (document.hidden) {
                    this.notifyIncoming(component, payload);
                }

                this.scrollChatToBottom(component);
                return;
            }

            // CHAT OPEN BUT DIFFERENT USER
            for (var x = 0; x < users.length; x++) {
                if (users[x].Id === payload.Sender_Id__c) {
                    users[x].unreadCount = (users[x].unreadCount || 0) + 1;
                    break;
                }
            }
            component.set("v.users", users);
            this.notifyIncoming(component, payload);
            // Move sender to top
            this.moveUserToTop(component, payload.Sender_Id__c);

        }.bind(this))).then(function (subscription) {
            component.set("v.subscription", subscription);
            component.set("v.isSubscribed", true);
            console.log("✅ SUBSCRIBED SUCCESSFULLY:", JSON.stringify(subscription));
        }).catch(function (error) {
            // ✅ NEW — subscription fail thay to pakdi levani
            console.log("❌ SUBSCRIBE FAILED:", JSON.stringify(error));
        });
    },

    subscribeStatus: function (component) {

        var empApi = component.find("empApi");
        empApi.subscribe("/event/Chat_Status_Event__e", -1, $A.getCallback(function (eventReceived) {
            var payload = eventReceived.data.payload;
            var users = component.get("v.users");
            for (var i = 0; i < users.length; i++) {
                if (users[i].Id == payload.User_Id__c) {
                    users[i].Online_Status__c = payload.Is_Online__c;
                    if (!payload.Is_Online__c) {
                        users[i].Last_Seen__c = new Date();
                    }
                    break;
                }
            }
            component.set("v.users", users);

            // Update selected user header also
            var selectedUser = component.get("v.selectedUser");
            if (selectedUser && selectedUser.Id === payload.User_Id__c) {
                selectedUser.Online_Status__c = payload.Is_Online__c;
                if (!payload.Is_Online__c) {
                    selectedUser.Last_Seen__c = new Date();
                }
                component.set("v.selectedUser", selectedUser);
            }
        })
        ).then(function (subscription) {
            component.set("v.statusSubscription", subscription);
        });
    },

    subscribeRead: function (component) {

        var empApi = component.find("empApi");
        empApi.subscribe(
            "/event/Chat_Read_Event__e", -1,
            $A.getCallback(function (eventReceived) {

                var payload = eventReceived.data.payload;
                var messages = component.get("v.messages") || [];
                for (var i = 0; i < messages.length; i++) {
                    if (messages[i].Id === payload.Message_Id__c) {
                        messages[i].Is_Read__c = true;
                        break;
                    }
                }
                component.set("v.messages", messages);
            })
        ).then(function (subscription) {
            component.set("v.readSubscription", subscription);
        });
    },

    subscribeTyping: function (component) {

        var empApi = component.find("empApi");
        empApi.subscribe("/event/Chat_Typing_Event__e", -1, $A.getCallback(function (eventReceived) {

            var payload = eventReceived.data.payload;
            var selectedUser = component.get("v.selectedUser");
            if (!selectedUser) {
                return;
            }
            if (payload.Sender_Id__c === selectedUser.Id && payload.Receiver_Id__c === sessionStorage.getItem("chatUserId")) {
                if (payload.Is_Typing__c) {
                    component.set("v.typingText", "Typing...");
                } else {
                    component.set("v.typingText", "");
                }
            }
        })
        ).then(function (subscription) {
            component.set("v.typingSubscription", subscription);
        });

    },

    unsubscribe: function (component) {

        var empApi = component.find("empApi");
        var subscription = component.get("v.subscription");
        if (subscription) {
            empApi.unsubscribe(subscription);
        }

        var statusSubscription = component.get("v.statusSubscription");
        if (statusSubscription) {
            empApi.unsubscribe(statusSubscription);
        }

        var typingSubscription = component.get("v.typingSubscription");
        if (typingSubscription) {
            empApi.unsubscribe(typingSubscription);
        }

        var readSubscription = component.get("v.readSubscription");
        if (readSubscription) {
            empApi.unsubscribe(readSubscription);
        }

        var deliverySubscription = component.get("v.deliverySubscription");
        if (deliverySubscription) {
            empApi.unsubscribe(deliverySubscription);
        }
    },

    subscribeDelivery: function (component) {

        var empApi = component.find("empApi");
        empApi.subscribe(
            "/event/Chat_Delivery_Event__e", -1,
            $A.getCallback(function (eventReceived) {

                var payload = eventReceived.data.payload;
                var messages = component.get("v.messages") || [];
                for (var i = 0; i < messages.length; i++) {
                    if (messages[i].Id === payload.Message_Id__c) {
                        messages[i].Delivered__c = true;
                        break;
                    }
                }
                component.set("v.messages", messages);
            })
        ).then(function (subscription) {
            component.set("v.deliverySubscription", subscription);
        });
    },

    // ChatSearch na matchIds ne user objects ma convert kari ne results dropdown ma batave chhe
    applyUserSearch: function (component, query, matchIds) {
        var q = (query || "").trim();

        if (!q) {
            component.set("v.searchResults", []);
            component.set("v.searchQuery", "");
            component.set("v.isSearching", false);
            return;
        }

        var byId = {};
        (component.get("v.users") || []).forEach(function (u) {
            byId[String(u.Id)] = u;
        });

        var results = [];
        matchIds.forEach(function (id) {
            if (byId[id]) { results.push(byId[id]); }
        });

        component.set("v.searchResults", results);
        component.set("v.searchQuery", q);          // NEW
        component.set("v.isSearching", true);
    },

    resetUserSearch: function (component) {
        component.set("v.isSearching", false);
        component.set("v.searchResults", []);
        component.set("v.searchQuery", "");          // NEW

        var s = component.find("userSearch");
        if (s) { s.reset(); }
    },
    heartbeat: function (component) {

        var action = component.get("c.updateHeartbeat");
        action.setParams({
            userId: sessionStorage.getItem("chatUserId")
        });
        $A.enqueueAction(action);
    },

    markDelivered: function (component, userId) {

        var action = component.get("c.markMessagesDelivered");
        action.setParams({
            loggedInUserId: sessionStorage.getItem("chatUserId"),
            selectedUserId: userId
        });
        $A.enqueueAction(action);
    },

    closeDeleteConfirm: function (component) {
        component.set("v.showDeleteConfirm", false);
        component.set("v.messageToDelete", "");
        component.set("v.deleteMode", "single");
        component.set("v.canDeleteForEveryone", false);
        component._clearTargetId = null;
    },

    showToast: function (message, type) {
        var toast = $A.get("e.force:showToast");
        if (toast) {
            toast.setParams({ message: message, type: type || "info", mode: "dismissible" });
            toast.fire();
        }
    },

    // DELETE FOR EVERYONE (sender only, today only - re-validated in Apex)
    executeDelete: function (component) {
        var self = this;
        var messageId = component.get("v.messageToDelete");
        var loggedInUserId = sessionStorage.getItem("chatUserId");

        self.closeDeleteConfirm(component);

        if (!messageId || !loggedInUserId) {
            console.error("MESSAGE ID OR USER ID MISSING");
            return;
        }

        var action = component.get("c.deleteMessage");
        action.setParams({ messageId: messageId, loggedInUserId: loggedInUserId });

        action.setCallback(this, function (response) {
            var result = response.getReturnValue();

            if (response.getState() === "SUCCESS" && result === "SUCCESS") {
                // Change ONLY the deleted message
                var updated = (component.get("v.messages") || []).map(function (msg) {
                    if (msg.Id !== messageId) { return msg; }

                    var deletedMsg = Object.assign({}, msg);
                    deletedMsg.Is_Deleted__c = true;
                    deletedMsg.Message__c = null;
                    deletedMsg.Attachment_Id__c = null;
                    deletedMsg.Attachment_Name__c = null;
                    deletedMsg.File_Size__c = null;
                    deletedMsg.Extra_Attachments__c = null;
                    self.applyAttachmentList(deletedMsg, []);
                    deletedMsg.Reactions__c = null;
                    deletedMsg.reactionList = [];
                    deletedMsg.Is_Pinned__c = false;
                    deletedMsg.Pinned_Time__c = null;
                    return deletedMsg;
                });
                component.set("v.messages", updated);
            } else if (result === "NOT_TODAY") {
                self.showToast("You can delete a message for everyone only on the day it was sent.", "warning");
            } else if (result === "NOT_ALLOWED") {
                self.showToast("Only the sender can delete a message for everyone.", "error");
            } else {
                console.error("DELETE FAILED:", result, response.getError());
                self.showToast("Unable to delete message", "error");
            }
        });
        $A.enqueueAction(action);
    },

    // DELETE FOR ME (any message, any date) - reuses existing bulk Apex method
    executeDeleteForMe: function (component) {
        var self = this;
        var messageId = component.get("v.messageToDelete");
        var loggedInUserId = sessionStorage.getItem("chatUserId");

        self.closeDeleteConfirm(component);

        if (!messageId || !loggedInUserId) {
            console.error("MESSAGE ID OR USER ID MISSING");
            return;
        }

        var action = component.get("c.deleteMessages");
        action.setParams({ messageIds: [messageId], loggedInUserId: loggedInUserId });

        action.setCallback(this, function (response) {
            var result = response.getReturnValue();

            if (response.getState() === "SUCCESS" && result === "SUCCESS") {
                // Remove it from MY screen only; no event is published, so the other user is unaffected
                var updated = (component.get("v.messages") || []).filter(function (msg) {
                    return String(msg.Id) !== String(messageId);
                });
                component.set("v.messages", updated);
            } else {
                console.error("DELETE FOR ME FAILED:", result, response.getError());
                self.showToast("Unable to delete message", "error");
            }
        });
        $A.enqueueAction(action);
    },

    executeClearChat: function (component) {

        var selectedUser = component.get("v.selectedUser");
        var loggedInUserId = sessionStorage.getItem("chatUserId");
        var targetId = component._clearTargetId || (selectedUser ? selectedUser.Id : null);
        component._clearTargetId = null;

        // Close modal immediately
        component.set("v.showDeleteConfirm", false);
        component.set("v.deleteMode", "single");

        if (!targetId || !loggedInUserId) {
            console.error("CHAT OR LOGGED IN USER MISSING");
            return;
        }

        var action = component.get("c.deleteEntireChat");
        action.setParams({
            loggedInUserId: loggedInUserId,
            selectedUserId: targetId
        });

        action.setCallback(this, function (response) {
            var state = response.getState();
            var result = response.getReturnValue();
            var toast = $A.get("e.force:showToast");

            if (state === "SUCCESS" && result === "SUCCESS") {
                // empty the screen only if that chat is the one currently open
                var sel = component.get("v.selectedUser");
                if (sel && sel.Id === targetId) {
                    component.set("v.messages", []);
                }

                if (toast) {
                    toast.setParams({
                        title: "Success",
                        message: "Chat deleted successfully",
                        type: "success",
                        mode: "dismissible"
                    });
                    toast.fire();
                }
            } else {
                console.error("DELETE CHAT FAILED:", state === "SUCCESS" ? result : response.getError());

                if (toast) {
                    toast.setParams({
                        title: "Error",
                        message: (state === "SUCCESS" && result) ? result : "Unable to delete chat",
                        type: "error",
                        mode: "dismissible"
                    });
                    toast.fire();
                }
            }
        });
        $A.enqueueAction(action);
    },

    notifyIncoming: function (component, payload) {

        var isGroup = payload.Event_Type__c === "GNEW";

        var muteId = isGroup
            ? payload.Conversation_Id__c
            : payload.Sender_Id__c;

        if (this.getMutedIds().indexOf(muteId) !== -1) {
            return;
        }

        var host = component.find("notifHost");

        if (!host || typeof host.show !== "function") {
            console.error("Notification host or show method not found");
            return;
        }

        var preview = this.buildNotificationPreview(payload);

        if (!preview) {
            return;
        }

        var users = component.get("v.users") || [];

        var gid = isGroup ? payload.Conversation_Id__c : null;

        var sender = null;
        var group = null;

        for (var i = 0; i < users.length; i++) {

            if (users[i].Id === payload.Sender_Id__c && !users[i].isGroup) {
                sender = users[i];
            }

            if (gid && users[i].Id === gid) {
                group = users[i];
            }
        }

        var senderName = sender ? sender.Full_Name__c : "Someone";
        var groupName = group ? group.Full_Name__c : "Group";

        var notificationData = {
            groupKey: isGroup ? ("G_" + gid) : payload.Sender_Id__c,
            action: "OPEN_CHAT",
            targetId: gid || payload.Sender_Id__c,
            title: isGroup ? groupName : senderName,
            initials: isGroup
                ? (group ? group.Initials || "" : "")
                : (sender ? sender.Initials || "" : "?"),
            message: isGroup
                ? senderName + ": " + preview
                : preview,
            timeLabel: payload.Sent_Time__c || new Date().toISOString(),
            isGroup: isGroup,
            groupId: gid
        };

        console.log("Notification Data:", JSON.stringify(notificationData));

        try {
            host.show(notificationData);
        } catch (e) {
            console.error("Notification Error:", e.message, e.stack);
        }
    },

    buildNotificationPreview: function (payload) {
        var type = payload.Message_Type__c;
        var text = (payload.Message__c || "").trim();

        var total = payload.Attachment_Id__c ? 1 : 0;
        if (payload.Extra_Attachments__c) {
            try { total += JSON.parse(payload.Extra_Attachments__c).length; } catch (e) { /* ignore */ }
        }
        if (total > 1) { return "📎 " + total + " attachments" + (text ? ": " + text : ""); }

        if (type === "Image") { return text ? "📷 " + text : "📷 Photo"; }
        if (type === "Video") { return text ? "🎥 " + text : "🎥 Video"; }
        if (type === "File") { return "📎 " + (payload.Attachment_Name__c || "File"); }
        return text;
    },

    moveUserToTop: function (component, userId) {
        var users = component.get("v.users") || [];
        var index = users.findIndex(function (user) {
            return user.Id === userId;
        });

        if (index === -1) {
            return;
        }

        var selectedUser = users.splice(index, 1)[0];
        users.unshift(selectedUser);
        component.set("v.users", this.applyPinnedOrder(component, users));
    },

    initEmojiPicker: function (component) {
        component.set("v.categoryTabs", [
            { key: 'recent', icon: '🕒' },
            { key: 'smileys_emotion', icon: '😀' },
            { key: 'people_body', icon: '👋' },
            { key: 'animals_nature', icon: '🐶' },
            { key: 'food_drink', icon: '🍔' },
            { key: 'travel_places', icon: '✈️' },
            { key: 'activities', icon: '⚽' },
            { key: 'objects', icon: '💡' },
            { key: 'symbols', icon: '❤️' },
            { key: 'flags', icon: '🚩' }
        ]);

        var stored = sessionStorage.getItem("chatRecentEmojis");
        component.set("v.recentEmojis", stored ? JSON.parse(stored) : []);

        // Fetch emoji data from Static Resource (same-origin, no CSP needed)
        var url = $A.get("$Resource.EmojiDataJSON");
        // var self = this;
        fetch(url)
            .then(function (res) {
                if (!res.ok) { throw new Error("HTTP " + res.status); }
                return res.json();
            })
            .then($A.getCallback(function (data) {
                if (component.isValid()) {
                    component.set("v.emojiData", data);
                }
            }))
            .catch(function (err) {
                console.log("Emoji data load failed", err);
            });
    },

    closeFilePreviewModal: function (component) {
        var files = component.get("v.selectedFiles") || [];
        files.forEach(function (f) {
            if (f.isVideo && f.previewUrl && f.previewUrl.indexOf("blob:") === 0) {
                URL.revokeObjectURL(f.previewUrl);
            }
        });

        component.set("v.selectedFiles", []);
        component.set("v.fileCaption", "");
        component.set("v.showFilePreview", false);
        component.set("v.activePreviewIndex", 0);

        var inputCmp = component.find("fileInput");
        var input = inputCmp ? inputCmp.getElement() : null;
        if (input) { input.value = ""; }
    },

    selectPreviewThumb: function (component, event) {
        var idx = parseInt(event.currentTarget.dataset.index, 10);
        component.set("v.activePreviewIndex", idx);
    },

    sendPreviewFiles: function (component) {
        var files = component.get("v.selectedFiles") || [];
        if (!files.length) {
            this.closeFilePreviewModal(component);
            return;
        }

        var caption = (component.get("v.fileCaption") || "").trim();

        component.set("v.selectedFiles", []);
        component.set("v.fileCaption", "");
        component.set("v.showFilePreview", false);
        component.set("v.activePreviewIndex", 0);

        this.sendAttachments(component, files, caption);
    },

    sendAttachments: function (component, files, caption) {
        var self = this;
        var senderId = sessionStorage.getItem("chatUserId");
        var selectedUser = component.get("v.selectedUser");
        if (!selectedUser) {
            alert("Please select user first");
            return;
        }

        var receiverId = selectedUser.Id;
        var tempId = "T" + Date.now();

        // ---- optimistic bubble with local previews ----
        var localList = files.map(function (f) {
            return {
                docId: null,
                name: f.name,
                size: f.file.size,
                type: f.isImage ? "Image" : (f.isVideo ? "Video" : "File"),
                localUrl: (f.isImage || f.isVideo) ? f.previewUrl : null
            };
        });

        var temp = {
            Id: tempId,
            Sender__c: senderId,
            Receiver__c: receiverId,
            Message__c: caption || "",
            Message_Type__c: localList[0].type,
            Attachment_Id__c: null,
            Attachment_Name__c: localList[0].name,
            File_Size__c: localList[0].size,
            isUploading: true,
            uploadFailed: false,
            Sent_Time__c: new Date(),
            Delivered__c: false,
            Is_Read__c: false
        };
        this.applyAttachmentList(temp, localList);

        var msgs = component.get("v.messages") || [];
        msgs.push(temp);
        component.set("v.messages", msgs);
        this.moveUserToTop(component, receiverId);
        this.scrollChatToBottom(component);

        var docIds = [];

        var markFailed = function (err) {
            console.log("sendAttachments failed:", JSON.stringify(err));
            if (!component.isValid()) { return; }

            // remove files that already reached Salesforce but never got attached to a message
            if (docIds.length) {
                var discard = component.get("c.discardUploadedFiles");
                discard.setParams({ docIds: docIds });
                $A.enqueueAction(discard);
            }

            var messages = component.get("v.messages") || [];
            for (var j = 0; j < messages.length; j++) {
                if (messages[j].Id === tempId) {
                    messages[j].isUploading = false;
                    messages[j].uploadFailed = true;
                    break;
                }
            }
            component.set("v.messages", messages);
        };

        var finalize = function () {
            var send = component.get("c.sendAttachmentMessage");
            send.setParams({
                senderId: senderId,
                receiverId: receiverId,
                caption: caption,
                docIds: docIds,
                tempId: tempId
            });

            send.setCallback(self, function (response) {
                if (!component.isValid()) { return; }
                if (response.getState() !== "SUCCESS") {
                    markFailed(response.getError());
                    return;
                }

                var raw = response.getReturnValue() || "";
                var sep = raw.indexOf("|");
                var roomId = raw.substring(0, sep);
                var infos = [];
                try { infos = JSON.parse(raw.substring(sep + 1)); } catch (e) { infos = []; }

                var messages = component.get("v.messages") || [];
                var updated = messages.map(function (m) {
                    // the platform event may already have swapped tempId -> roomId
                    if (m.Id !== tempId && m.Id !== roomId) { return m; }
                    var copy = Object.assign({}, m, {
                        Id: roomId,
                        Delivered__c: true,
                        isUploading: false,
                        uploadFailed: false
                    });
                    return self.applyAttachmentList(copy, infos);
                });
                component.set("v.messages", updated);

                files.forEach(function (f) {
                    if (f.isVideo && f.previewUrl && f.previewUrl.indexOf("blob:") === 0) {
                        URL.revokeObjectURL(f.previewUrl);
                    }
                });
            });
            $A.enqueueAction(send);
        };

        // upload one by one (small Aura payloads), then create ONE message
        var uploadNext = function (i) {
            if (i >= files.length) { finalize(); return; }
            var up = component.get("c.uploadChatFile");
            up.setParams({ base64Data: files[i].base64, fileName: files[i].name });
            up.setCallback(self, function (r) {
                if (!component.isValid()) { return; }
                if (r.getState() !== "SUCCESS") { markFailed(r.getError()); return; }
                docIds.push(r.getReturnValue());
                uploadNext(i + 1);
            });
            $A.enqueueAction(up);
        };
        uploadNext(0);
    },

    // I did not see this in the ChatUserList helper you pasted, although the controller calls it
    removeSelectedFile: function (component, event) {
        var idx = parseInt(event.currentTarget.dataset.index, 10);
        var files = (component.get("v.selectedFiles") || []).slice();
        var removed = files.splice(idx, 1)[0];
        if (removed && removed.isVideo && removed.previewUrl && removed.previewUrl.indexOf("blob:") === 0) {
            URL.revokeObjectURL(removed.previewUrl);
        }

        if (!files.length) {
            component.set("v.selectedFiles", []);
            this.closeFilePreviewModal(component);
            return;
        }

        var active = component.get("v.activePreviewIndex") || 0;
        if (active >= files.length) { active = files.length - 1; }
        else if (idx < active) { active = active - 1; }

        component.set("v.selectedFiles", files);
        component.set("v.activePreviewIndex", active);
    },

    closeImagePreview: function (component) {
        component.set("v.showImagePreview", false);
        component.set("v.previewImageUrl", null);
    },

    formatFileSize: function (bytes) {
        if (!bytes && bytes !== 0) { return ''; }
        if (bytes < 1024) { return bytes + ' B'; }
        if (bytes < 1024 * 1024) { return (bytes / 1024).toFixed(1) + ' KB'; }
        return (bytes / (1024 * 1024)).toFixed(1) + ' MB';
    },

    getFileIcon: function (fileName) {

        var ext = (fileName || '').split('.').pop().toLowerCase();
        var iconMap = {
            pdf: 'doctype:pdf',
            doc: 'doctype:word',
            docx: 'doctype:word',
            xls: 'doctype:excel',
            xlsx: 'doctype:excel',
            csv: 'doctype:csv',
            ppt: 'doctype:ppt',
            pptx: 'doctype:ppt',
            txt: 'doctype:txt',
            rtf: 'doctype:txt',
            zip: 'doctype:zip',
            rar: 'doctype:zip'
        };
        return iconMap[ext] || 'doctype:unknown';
    },

    getFileTypeLabel: function (fileName) {
        var ext = (fileName || '').split('.').pop().toUpperCase();
        return ext || 'FILE';
    },

    enrichFileMessages: function (messages) {
        var self = this;
        (messages || []).forEach(function (m) {
            if (m.Message_Type__c === 'File') {
                m.fileIcon = self.getFileIcon(m.Attachment_Name__c);
                m.fileTypeLabel = self.getFileTypeLabel(m.Attachment_Name__c);
                m.fileSizeDisplay = self.formatFileSize(m.File_Size__c);
            }
        });
    },

    enrichReactions: function (component, messages) {
        var self = this;
        (messages || []).forEach(function (m) {
            m.reactionList = self.buildReactionList(component, m.Reactions__c);
        });
    },

    parseReactions: function (json) {
        if (!json) { return []; }
        try {
            var arr = JSON.parse(json);
            return Array.isArray(arr) ? arr : [];
        } catch (e) {
            return [];
        }
    },

    buildReactionList: function (component, json) {
        var me = sessionStorage.getItem("chatUserId");
        var users = component.get("v.users") || [];

        var nameOf = function (id) {
            if (id === me) { return "You"; }
            for (var i = 0; i < users.length; i++) {
                if (users[i].Id === id) { return users[i].Full_Name__c; }
            }
            return "";
        };

        return this.parseReactions(json).map(function (en) {
            var ids = en.u || [];
            return {
                emoji: en.e,
                count: ids.length,
                mine: ids.indexOf(me) !== -1,
                names: ids.map(nameOf).filter(Boolean).join(", ")
            };
        });
    },

    // Same toggle rule as Apex, applied locally when the other user reacts
    applyReactionToggle: function (component, messageId, emoji, reactorId) {
        if (!messageId || !emoji || !reactorId) { return; }

        var messages = component.get("v.messages") || [];
        for (var i = 0; i < messages.length; i++) {
            if (messages[i].Id !== messageId) { continue; }

            var entries = this.parseReactions(messages[i].Reactions__c);
            var idx = -1;
            for (var j = 0; j < entries.length; j++) {
                if (entries[j].e === emoji) { idx = j; break; }
            }

            if (idx === -1) {
                entries.push({ e: emoji, u: [reactorId] });
            } else {
                var u = entries[idx].u || [];
                var pos = u.indexOf(reactorId);
                if (pos === -1) {
                    u.push(reactorId);
                    entries[idx].u = u;
                } else {
                    u.splice(pos, 1);
                    if (u.length === 0) { entries.splice(idx, 1); }
                }
            }

            var json = entries.length ? JSON.stringify(entries) : null;
            messages[i] = Object.assign({}, messages[i], {
                Reactions__c: json,
                reactionList: this.buildReactionList(component, json)
            });
            component.set("v.messages", messages);
            return;
        }
        // message not in the currently open chat → nothing to update;
        // Reactions__c is loaded from the DB when that chat is opened.
    },

    // ===================== MULTI-ATTACHMENT HELPERS (same in both helpers) =====================
    buildAttachmentView: function (a) {
        var type = a.type || 'File';
        return {
            docId: a.docId || null,
            name: a.name,
            size: a.size,
            type: type,
            isImage: type === 'Image',
            isVideo: type === 'Video',
            isFile: type !== 'Image' && type !== 'Video',
            url: a.docId ? '/sfc/servlet.shepherd/document/download/' + a.docId : (a.localUrl || null),
            localUrl: a.localUrl || null,
            sizeDisplay: this.formatFileSize(a.size),
            typeLabel: this.getFileTypeLabel(a.name),
            icon: this.getFileIcon(a.name)
        };
    },

    // plain list [{docId,name,size,type,localUrl?}] -> all derived fields used by the template
    applyAttachmentList: function (msg, list) {
        var self = this;
        var views = (list || []).map(function (a) { return self.buildAttachmentView(a); });
        var media = views.filter(function (v) { return !v.isFile; });
        var files = views.filter(function (v) { return v.isFile; });

        msg.attachments = views;
        msg.mediaList = media;
        msg.fileList = files;
        msg.hasMedia = media.length > 0;
        msg.hasFiles = files.length > 0;
        msg.gridClass = media.length > 1 ? 'multi' : 'single';
        msg.allDocIds = views.map(function (v) { return v.docId; }).filter(Boolean).join(',');
        msg.allAttachmentNames = views.map(function (v) { return v.name; }).join(' ');
        return msg;
    },

    // Attachment_* fields + Extra_Attachments__c (JSON)  ->  plain list. Works for records AND event payloads.
    extractAttachmentList: function (src) {
        var list = [];
        if (src.Attachment_Id__c) {
            list.push({
                docId: src.Attachment_Id__c,
                name: src.Attachment_Name__c,
                size: src.File_Size__c,
                type: src.Message_Type__c
            });
        }
        if (src.Extra_Attachments__c) {
            try {
                var extra = JSON.parse(src.Extra_Attachments__c);
                if (Array.isArray(extra)) { list = list.concat(extra); }
            } catch (e) { /* ignore bad json */ }
        }
        return list;
    },

    enrichAttachments: function (messages) {
        var self = this;
        (messages || []).forEach(function (m) {
            if (m.isUploading) { return; }   // optimistic bubble already has its local list
            self.applyAttachmentList(m, self.extractAttachmentList(m));
        });
    },

    messagePreview: function (m) {
        if (m.Message__c) { return m.Message__c; }
        var a = m.attachments || [];
        if (!a.length) { return ''; }
        if (a.length === 1) {
            if (a[0].isImage) { return '📷 Photo'; }
            if (a[0].isVideo) { return '🎥 Video'; }
            return '📎 ' + (a[0].name || 'File');
        }
        var imgs = a.filter(function (x) { return x.isImage; }).length;
        var vids = a.filter(function (x) { return x.isVideo; }).length;
        if (imgs === a.length) { return '📷 ' + a.length + ' photos'; }
        if (vids === a.length) { return '🎥 ' + a.length + ' videos'; }
        return '📎 ' + a.length + ' attachments';
    },

    // GINFO: group created / renamed / members changed -> refresh list (debounced) + open chat
    refreshGroups: function (component, payload) {
        var self = this;
        window.clearTimeout(component._grpTimer);
        component._grpTimer = window.setTimeout($A.getCallback(function () {
            if (!component.isValid()) { return; }
            var sel = component.get("v.selectedUser");
            self.loadUsers(component);
            if (sel && sel.isGroup && sel.Id === payload.Conversation_Id__c) {
                self.loadMessages(component);
                self.loadGroupReceipts(component);
            }
        }), 400);
    },

    // GEDIT / GDELETE / GREACTION / my own GNEW echo -> same shape the 1:1 branches already understand
    groupEventToLocal: function (payload) {
        var me = sessionStorage.getItem("chatUserId");
        var local = Object.assign({}, payload);
        local.Event_Type__c = payload.Event_Type__c.substring(1);
        local.Receiver_Id__c = (local.Event_Type__c === "NEW" && payload.Sender_Id__c === me)
            ? payload.Conversation_Id__c   // so moveUserToTop moves the group
            : me;                          // so the "is it for me" checks pass
        return local;
    },

    // someone else's message in a group
    handleGroupMessage: function (component, payload) {
        var me = sessionStorage.getItem("chatUserId");
        var gid = payload.Conversation_Id__c;
        var selected = component.get("v.selectedUser");
        var isOpen = !!(selected && selected.isGroup && selected.Id === gid);

        this.moveUserToTop(component, gid);

        if (isOpen) {
            var messages = component.get("v.messages") || [];
            var exists = messages.some(function (m) { return m.Id === payload.Chat_Room_Id__c; });
            if (!exists) {
                var incoming = {
                    Id: payload.Chat_Room_Id__c,
                    Sender__c: payload.Sender_Id__c,
                    Conversation__c: gid,
                    Message__c: payload.Message__c,
                    Message_Type__c: payload.Message_Type__c,
                    Attachment_Id__c: payload.Attachment_Id__c,
                    Attachment_Name__c: payload.Attachment_Name__c,
                    File_Size__c: payload.File_Size__c,
                    Extra_Attachments__c: payload.Extra_Attachments__c || null,
                    CreatedDate: payload.Sent_Time__c,
                    Sent_Time__c: payload.Sent_Time__c,
                    Delivered__c: false,
                    Is_Read__c: false,
                    Is_Edited__c: false,
                    Is_Deleted__c: false,
                    Reply_Data__c: payload.Reply_Data__c || null
                };
                this.applyAttachmentList(incoming, this.extractAttachmentList(incoming));
                messages.push(incoming);
                component.set("v.messages", messages);
            }
            var read = component.get("c.markGroupRead");
            read.setParams({ groupId: gid, userId: me });
            $A.enqueueAction(read);

            if (document.hidden) { this.notifyIncoming(component, payload); }
            this.scrollChatToBottom(component);
            return;
        }

        var del = component.get("c.markGroupDelivered");
        del.setParams({ groupId: gid, userId: me });
        $A.enqueueAction(del);

        var users = component.get("v.users") || [];
        for (var i = 0; i < users.length; i++) {
            if (users[i].Id === gid) { users[i].unreadCount = (users[i].unreadCount || 0) + 1; break; }
        }
        component.set("v.users", users);
        this.notifyIncoming(component, payload);
    },

    loadGroupReceipts: function (component) {
        var sel = component.get("v.selectedUser");
        if (!sel || !sel.isGroup || sel.isLeft) {
            component.set("v.groupReceipts", null);
            return;
        }
        var a = component.get("c.getGroupReceipts");
        a.setParams({ groupId: sel.Id, userId: sessionStorage.getItem("chatUserId") });
        a.setCallback(this, function (r) {
            if (!component.isValid() || r.getState() !== "SUCCESS") { return; }
            var cur = component.get("v.selectedUser");
            if (cur && cur.Id === sel.Id) { component.set("v.groupReceipts", r.getReturnValue()); }
        });
        $A.enqueueAction(a);
    },

    // someone's receipt changed -> refresh ticks of the open group (debounced)
    scheduleReceipts: function (component, groupId) {
        var self = this;
        var sel = component.get("v.selectedUser");
        if (!sel || !sel.isGroup || sel.Id !== groupId) { return; }
        window.clearTimeout(component._rcptTimer);
        component._rcptTimer = window.setTimeout($A.getCallback(function () {
            if (component.isValid()) { self.loadGroupReceipts(component); }
        }), 300);
    },

    markAllGroupsDelivered: function (component, users) {
        if (!(users || []).some(function (u) { return u.isGroup; })) { return; }
        var a = component.get("c.markAllGroupsDelivered");
        a.setParams({ userId: sessionStorage.getItem("chatUserId") });
        $A.enqueueAction(a);
    },

    MAX_PINNED: 3,

    pinKey: function () {
        return "chatPinned_" + sessionStorage.getItem("chatUserId");
    },

    getPinnedIds: function () {
        try {
            var a = JSON.parse(localStorage.getItem(this.pinKey()) || "[]");
            return Array.isArray(a) ? a : [];
        } catch (e) {
            return [];
        }
    },

    savePinnedIds: function (ids) {
        try { localStorage.setItem(this.pinKey(), JSON.stringify(ids)); } catch (e) { /* ignore */ }
    },

    // pinned users first (in pin order, newest pin on top), everyone else keeps their current order
    applyPinnedOrder: function (component, users) {
        var pinned = this.getPinnedIds();
        var muted = this.getMutedIds();
        var top = [];
        var rest = [];
        (users || []).forEach(function (u) {
            u.isMuted = muted.indexOf(u.Id) !== -1;
            if (pinned.indexOf(u.Id) !== -1) {
                u.isPinned = true;
                top.push(u);
            } else {
                u.isPinned = false;
                rest.push(u);
            }
        });
        top.sort(function (a, b) { return pinned.indexOf(a.Id) - pinned.indexOf(b.Id); });
        return top.concat(rest);
    },

    togglePinUser: function (component, userId) {
        if (!userId) { return; }
        var ids = this.getPinnedIds();
        var idx = ids.indexOf(userId);

        if (idx === -1) {
            ids.unshift(userId);
            this.savePinnedIds(ids);
            component.set("v.users", this.applyPinnedOrder(component, component.get("v.users") || []));
            this.showToast("Chat pinned", "success");
        } else {
            ids.splice(idx, 1);
            this.savePinnedIds(ids);
            // reload so the unpinned chat goes back to its place by last message time
            this.loadUsers(component);
            this.showToast("Chat unpinned", "success");
        }
    },

    openUserMenu: function (component, id, rect) {
        var width = 170;
        var left = Math.max(8, rect.right - width);
        var top = rect.bottom + 4;
        if (top + 150 > window.innerHeight) { top = rect.top - 146; }   // was 100 / 96   

        component.set("v.userMenuIsPinned", this.getPinnedIds().indexOf(id) !== -1);
        component.set("v.userMenuIsMuted", this.getMutedIds().indexOf(id) !== -1);
        component.set("v.userMenuStyle", "top:" + top + "px;left:" + left + "px;");
        component.set("v.openUserMenuId", id);
        this.listenUserMenuOutside(component);
    },

    closeUserMenu: function (component) {
        this.removeUserMenuListeners(component);
        if (component.isValid()) { component.set("v.openUserMenuId", ""); }
    },

    listenUserMenuOutside: function (component) {
        var self = this;
        this.removeUserMenuListeners(component);

        var onClick = $A.getCallback(function (e) {
            if (!component.isValid()) { return; }
            var t = e.target;
            if (t && t.closest && (t.closest(".userMenuPopup") || t.closest(".userMoreBtn"))) { return; }
            self.closeUserMenu(component);
        });
        var onScroll = $A.getCallback(function () {
            if (component.isValid()) { self.closeUserMenu(component); }
        });

        component._userMenuClick = onClick;
        component._userMenuScroll = onScroll;
        document.addEventListener("click", onClick, true);
        document.addEventListener("scroll", onScroll, true);
    },

    removeUserMenuListeners: function (component) {
        if (component._userMenuClick) {
            document.removeEventListener("click", component._userMenuClick, true);
            component._userMenuClick = null;
        }
        if (component._userMenuScroll) {
            document.removeEventListener("scroll", component._userMenuScroll, true);
            component._userMenuScroll = null;
        }
    },

    muteKey: function () {
        return "chatMuted_" + sessionStorage.getItem("chatUserId");
    },

    getMutedIds: function () {
        try {
            var a = JSON.parse(localStorage.getItem(this.muteKey()) || "[]");
            return Array.isArray(a) ? a : [];
        } catch (e) {
            return [];
        }
    },

    saveMutedIds: function (ids) {
        try { localStorage.setItem(this.muteKey(), JSON.stringify(ids)); } catch (e) { /* ignore */ }
    },

    toggleMuteUser: function (component, userId) {
        if (!userId) { return; }
        var ids = this.getMutedIds();
        var idx = ids.indexOf(userId);

        if (idx === -1) {
            ids.push(userId);
            this.saveMutedIds(ids);
            // remove a notification that is already on screen for this chat
            var host = component.find("notifHost");
            if (host) { host.dismissByKey(userId); }
            this.showToast("Chat muted", "success");
        } else {
            ids.splice(idx, 1);
            this.saveMutedIds(ids);
            this.showToast("Chat unmuted", "success");
        }
        component.set("v.users", this.applyPinnedOrder(component, component.get("v.users") || []));
    },

    // newest chat first (groups and users together); chats with no messages keep their original order
    sortByLastMessage: function (list, times) {
        var indexed = list.map(function (u, i) {
            return { u: u, i: i, t: times[u.Id] || 0 };
        });
        indexed.sort(function (a, b) { return (b.t - a.t) || (a.i - b.i); });
        return indexed.map(function (x) { return x.u; });
    },

})