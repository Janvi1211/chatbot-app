({
    sendMessage: function (component) {

        var self = this;

        if (this.isLeftGroup(component)) {
            return;
        }

        // files selected in the tray -> send them as ONE message (caption = typed text)
        if ((component.get("v.selectedFiles") || []).length) {
            this.sendSelectedFiles(component);
            return;
        }

        var senderId = sessionStorage.getItem("chatUserId");
        var selectedUser = component.get("v.selectedUser");
        if (!selectedUser) {
            alert("Please select user first");
            return;
        }

        var receiverId = selectedUser.Id;
        this.stopTyping(component);
        var message = component.get("v.message");
        if (!message || message.trim() === "") {
            return;
        }

        var tempId = "TEMP_" + Date.now();
        var replyTo = component.get("v.replyTo");
        var replyData = replyTo ? JSON.stringify(replyTo) : null;

        var payload = {
            ChatRoomId__c: tempId,
            Sender_Id__c: senderId,
            Receiver_Id__c: receiverId,
            Message__c: message,
            SentTime__c: new Date(),
            Delivered__c: false,
            Reply_Data__c: replyData
        };
        this.appendMessage(component, payload);
        this.moveUserToTop(component, receiverId);

        component.set("v.message", "");
        component.set("v.replyTo", null);
        window.setTimeout($A.getCallback(function () {
            var body = component.find("chatBody");
            if (body) {
                body.getElement().scrollTop = body.getElement().scrollHeight;
            }
        }), 50);

        var action;
        if (selectedUser.isGroup) {
            action = component.get("c.sendGroupMessage");
            action.setParams({ senderId: senderId, groupId: receiverId, message: message, tempId: tempId, replyData: replyData });
        } else if (replyData) {
            action = component.get("c.sendReplyMessage");
            action.setParams({ senderId: senderId, receiverId: receiverId, message: message, tempId: tempId, replyData: replyData });
        } else {
            action = component.get("c.sendMessage");
            action.setParams({ senderId: senderId, receiverId: receiverId, message: message, tempId: tempId });
        }

        action.setCallback(this, function (response) {
            if (response.getState() !== "SUCCESS") {
                var errs = response.getError();
                var msg = errs && errs[0] && errs[0].message;
                if (msg === "BLOCKED") {
                    component.set("v.messages", (component.get("v.messages") || []).filter(function (m) { return m.Id !== tempId; }));
                    self.showToast("You can't send messages to this user", "error");
                } else {
                    console.log(errs);
                }
            }
        });
        $A.enqueueAction(action);
    },

    childTyping: function (component) {
        this.sendTyping(component, true);

        var timer = component.get("v.typingTimer");
        if (timer) {
            window.clearTimeout(timer);
        }

        var self = this;
        timer = window.setTimeout(
            $A.getCallback(function () {
                self.sendTyping(component, false);
                component.set("v.typingTimer", null);
            }), 2000
        );
        component.set("v.typingTimer", timer);
    },

    stopTyping: function (component) {
        var timer = component.get("v.typingTimer");
        if (timer) {
            window.clearTimeout(timer);
            component.set("v.typingTimer", null);
        }
        this.sendTyping(component, false);
    },

    sendTyping: function (component, isTyping) {
        var senderId = sessionStorage.getItem("chatUserId");
        var selectedUser = component.get("v.selectedUser");

        if (!senderId || !selectedUser || !selectedUser.Id || selectedUser.isGroup) { return; }

        var action = component.get("c.sendTypingEvent");
        action.setParams({
            senderId: senderId,
            receiverId: selectedUser.Id,
            typing: isTyping
        });

        action.setCallback(this, function (response) {
            if (response.getState() !== "SUCCESS") {
                console.error("Typing event failed:", response.getError());
            }
        });
        $A.enqueueAction(action);
    },

    subscribeTyping: function (component) {
        var empApi = component.find("empApi");
        var channel = component.get("v.typingChannel");
        var self = this;

        if (!empApi || !channel || component.get("v.typingSubscription")) {
            return;
        }

        var callback = function (message) {
            $A.getCallback(function () {
                if (!component.isValid()) {
                    return;
                }

                var payload = message && message.data && message.data.payload;
                if (!payload) {
                    return;
                }

                var currentUserId = sessionStorage.getItem("chatUserId");
                var selectedUser = component.get("v.selectedUser");
                var receiverId = String(payload.Receiver_Id__c || "");
                var senderId = String(payload.Sender_Id__c || "");
                var isTyping = payload.Is_Typing__c === true ||
                    payload.Is_Typing__c === "true";

                // Only show the selected contact's typing event for this user.
                if (receiverId !== String(currentUserId || "")) {
                    return;
                }

                if (!selectedUser || senderId !== String(selectedUser.Id || "")) {
                    return;
                }

                component.set("v.typingText", isTyping ? "typing" : "");
            })();
        };

        empApi.subscribe(channel, -1, callback).then(
            $A.getCallback(function (subscription) {
                if (component.isValid()) {
                    component.set("v.typingSubscription", subscription);
                }
            })
        ).catch(function (error) {
            console.error("Typing event subscription failed:", error);
        });
    },

    appendMessage: function (component, payload) {

        // Ignore empty text events (no text, no file). They are the blank bubble.
        var hasText = payload.Message__c && String(payload.Message__c).trim() !== "";
        var hasFile = payload.Attachment_Id__c || payload.Attachment_Name__c ||
            payload.Message_Type__c === 'Image' ||
            payload.Message_Type__c === 'Video' ||
            payload.Message_Type__c === 'File';
        if (!hasText && !hasFile) {
            return;
        }

        var msgs = component.get("v.messages") || [];
        var msgId = payload.Chat_Room_Id__c || payload.ChatRoomId__c;
        var tempId = payload.Temp_Id__c;

        var type = payload.Message_Type__c || 'Text';
        var attName = payload.Attachment_Name__c || null;
        var size = payload.File_Size__c;

        var newMsg = {
            Id: msgId,
            Sender__c: payload.Sender_Id__c,
            Receiver__c: payload.Receiver_Id__c,
            Message__c: payload.Message__c,
            Message_Type__c: type,
            Attachment_Id__c: payload.Attachment_Id__c || null,
            Attachment_Name__c: attName,
            File_Size__c: size,
            fileSizeDisplay: size ? this.formatFileSize(size) : null,
            fileTypeLabel: (type === 'File' && attName) ? this.getFileTypeLabel(attName) : null,
            fileIcon: (type === 'File' && attName) ? this.getFileIcon(attName) : null,
            Sent_Time__c: payload.Sent_Time__c || payload.SentTime__c,
            CreatedDate: payload.Sent_Time__c || payload.SentTime__c,
            Delivered__c: payload.Delivered__c || false,
            Is_Read__c: false,
            Reply_Data__c: payload.Reply_Data__c || null
        };

        // If the message is already there (real Id or temp Id), update it instead of adding a second bubble
        for (var i = 0; i < msgs.length; i++) {
            if (msgs[i].Id === msgId || (tempId && msgs[i].Id === tempId)) {
                if (msgs[i].LocalPreviewUrl) { newMsg.LocalPreviewUrl = msgs[i].LocalPreviewUrl; }
                msgs[i] = Object.assign({}, msgs[i], newMsg);
                component.set("v.messages", msgs);
                return;
            }
        }

        msgs.push(newMsg);
        component.set("v.messages", msgs);

        window.setTimeout($A.getCallback(function () {
            var body = component.find("chatBody");
            if (body) {
                body.getElement().scrollTop = body.getElement().scrollHeight;
            }
        }), 30);
    },

    startEditMessage: function (component, event) {
        var msgId = event.currentTarget.dataset.id;
        var messages = component.get("v.messages") || [];
        var target = messages.find(function (m) { return m.Id === msgId; });
        if (!target) { return; }
        component.set("v.editError", "");
        component.set("v.editingMessageId", msgId);
        component._savingEdit = false;
        component.set("v.isSavingEdit", false);
        component.set("v.isEditing", true);
        component.set("v.editText", target.Message__c);
        component.set("v.editingRemoveAttachment", false);
        component.set("v.editExistingAttachments",
            (target.attachments || []).filter(function (a) { return a.docId; }));
        component.set("v.editNewFiles", []);

        window.setTimeout($A.getCallback(function () {
            var el = component.getElement().querySelector(".editTextarea");
            if (el) {
                el.focus();
                el.setSelectionRange(el.value.length, el.value.length);
            }
        }), 0);
    },

    cancelEdit: function (component) {
        component.set("v.isSavingEdit", false);
        (component.get("v.editNewFiles") || []).forEach(function (f) {
            if (f.isVideo && f.previewUrl && f.previewUrl.indexOf("blob:") === 0) {
                URL.revokeObjectURL(f.previewUrl);
            }
        });

        component.set("v.showEditEmojiPicker", false);
        component.set("v.isEditing", false);
        component.set("v.editingMessageId", null);
        component.set("v.editText", "");
        component.set("v.editExistingAttachments", []);
        component.set("v.editNewFiles", []);
        component.set("v.isEditDraggingFile", false);
        component._savingEdit = false;
        component.set("v.editError", "");
        component.set("v.isSavingEdit", false);

        var input = component.find("editFileInput");
        if (input && input.getElement) {
            var el = input.getElement();
            if (el) { el.value = null; }
        }
    },

    removeEditingAttachment: function (component, event) {
        event.stopPropagation();
        component.set("v.editError", "");
        var docId = event.currentTarget.getAttribute("data-docid");
        component.set("v.editExistingAttachments",
            (component.get("v.editExistingAttachments") || []).filter(function (a) { return a.docId !== docId; }));
    },

    removeEditNewFile: function (component, event) {
        event.stopPropagation();
        component.set("v.editError", "");
        var idx = parseInt(event.currentTarget.getAttribute("data-index"), 10);
        var list = (component.get("v.editNewFiles") || []).slice();
        var removed = list.splice(idx, 1)[0];
        if (removed && removed.isVideo && removed.previewUrl && removed.previewUrl.indexOf("blob:") === 0) {
            URL.revokeObjectURL(removed.previewUrl);
        }
        component.set("v.editNewFiles", list);
    },

    prepareEditFiles: function (component, files) {
        var MAX_SIZE = 5 * 1024 * 1024;
        var existingAtts = component.get("v.editExistingAttachments") || [];
        var newFiles = component.get("v.editNewFiles") || [];
        var room = 10 - existingAtts.length - newFiles.length;

        var keyOf = function (name, size) { return (name || "").toLowerCase() + "|" + size; };
        var seen = {};
        existingAtts.forEach(function (a) { seen[keyOf(a.name, a.size)] = true; });
        newFiles.forEach(function (f) { seen[keyOf(f.name, f.size)] = true; });

        var valid = [];
        var duplicates = [];
        var tooMany = false;

        files.forEach(function (file) {
            var k = keyOf(file.name, file.size);
            if (seen[k]) { duplicates.push(file.name); return; }
            if (file.size > MAX_SIZE) {
                alert(file.name + " — file is more than 5MB.");
                return;
            }
            if (valid.length >= room) { tooMany = true; return; }
            seen[k] = true;
            valid.push(file);
        });

        var dupMsg = "";
        if (duplicates.length) {
            dupMsg = duplicates.length === 1
                ? "This file is already added: " + duplicates[0]
                : duplicates.length + " files are already added (duplicates skipped)";
            component.set("v.editError", dupMsg);
        } else {
            component.set("v.editError", "");
        }
        if (tooMany) { alert("You can attach up to 10 files per message."); }
        if (!valid.length) { return; }

        var reads = valid.map(function (file) {
            var isImage = !!file.type && file.type.indexOf("image/") === 0;
            var isVideo = !!file.type && file.type.indexOf("video/") === 0;
            return new Promise(function (resolve) {
                var reader = new FileReader();
                reader.onload = function () {
                    resolve({
                        file: file,
                        name: file.name,
                        type: file.type,
                        size: file.size,
                        isImage: isImage,
                        isVideo: isVideo,
                        base64: reader.result.split(",")[1],
                        // CSP media-src blocks data: URIs for <video>; blob: works
                        previewUrl: isVideo ? URL.createObjectURL(file) : (isImage ? reader.result : null)
                    });
                };
                reader.onerror = function () { resolve(null); };
                reader.readAsDataURL(file);
            });
        });

        Promise.all(reads).then($A.getCallback(function (results) {
            if (!component.isValid()) { return; }
            var current = component.get("v.editNewFiles") || [];
            component.set("v.editNewFiles", current.concat(results.filter(Boolean)));
        }));
    },

    discardUploaded: function (component, docIds) {
        if (!docIds || !docIds.length) { return; }
        var a = component.get("c.discardUploadedFiles");
        a.setParams({ docIds: docIds });
        $A.enqueueAction(a);
    },

    saveEditMessage: function (component) {
        var self = this;
        if (component._savingEdit) { return; }

        var newText = (component.get("v.editText") || "").trim();
        var msgId = component.get("v.editingMessageId");
        if (!msgId) { this.cancelEdit(component); return; }

        var messages = component.get("v.messages") || [];
        var current = messages.find(function (m) { return m.Id === msgId; });
        if (!current) { this.cancelEdit(component); return; }

        var keep = component.get("v.editExistingAttachments") || [];
        var newFiles = component.get("v.editNewFiles") || [];
        var keepIds = keep.map(function (a) { return a.docId; });
        var removedIds = (current.attachments || [])
            .filter(function (a) { return a.docId && keepIds.indexOf(a.docId) === -1; })
            .map(function (a) { return a.docId; });

        if (!newText && !keep.length && !newFiles.length) {
            component.set("v.editError", "Message can't be empty. Add some text or an attachment.");
            return;
        }
        component.set("v.editError", "");

        var unchanged = newText === (current.Message__c || "") && !removedIds.length && !newFiles.length;
        if (unchanged) { this.cancelEdit(component); return; }

        component._savingEdit = true;
        component.set("v.isSavingEdit", true);

        var uploaded = [];
        var fail = function (text, closeEdit) {
            component._savingEdit = false;
            component.set("v.isSavingEdit", false);
            self.discardUploaded(component, uploaded);
            if (text === "Message can't be empty") {
                component.set("v.editError", "Message can't be empty. Add some text or an attachment.");
            } else {
                self.showToast(text || "Could not save changes", "error");
            }
            if (closeEdit) { self.cancelEdit(component); }
        };

        var callEdit = function () {
            var action = component.get("c.editMessageAttachments");
            action.setParams({
                messageId: msgId,
                loggedInUserId: sessionStorage.getItem("chatUserId"),
                newMessage: newText,
                removeDocIds: removedIds,
                addDocIds: uploaded
            });

            action.setCallback(self, function (response) {
                if (!component.isValid()) { return; }
                if (response.getState() !== "SUCCESS") {
                    console.error(JSON.stringify(response.getError()));
                    fail("Could not save changes");
                    return;
                }

                var raw = response.getReturnValue() || "";
                var sep = raw.indexOf("|");
                var status = sep === -1 ? raw : raw.substring(0, sep);

                if (status !== "SUCCESS") {
                    var closes = (status === "NOT_ALLOWED" || status === "DELETED" || status === "NOT_FOUND");
                    var texts = {
                        NOT_ALLOWED: "You can only edit your own messages",
                        DELETED: "This message was deleted",
                        NOT_FOUND: "Message not found",
                        EMPTY: "Message can't be empty",
                        TOO_MANY: "You can attach up to 10 files per message",
                        INVALID_ATTACHMENT: "Could not attach one of the files"
                    };
                    fail(texts[status], closes);
                    return;
                }

                var list = [];
                try { list = JSON.parse(raw.substring(sep + 1)); } catch (e) { list = []; }

                var msgs = component.get("v.messages") || [];
                for (var i = 0; i < msgs.length; i++) {
                    if (msgs[i].Id !== msgId) { continue; }
                    var copy = Object.assign({}, msgs[i]);
                    var first = list[0];
                    copy.Message__c = newText || null;
                    copy.Is_Edited__c = true;
                    copy.Message_Type__c = first ? first.type : 'Text';
                    copy.Attachment_Id__c = first ? first.docId : null;
                    copy.Attachment_Name__c = first ? first.name : null;
                    copy.File_Size__c = first ? first.size : null;
                    copy.Extra_Attachments__c = list.length > 1 ? JSON.stringify(list.slice(1)) : null;
                    self.applyAttachmentList(copy, list);
                    msgs[i] = copy;
                    break;
                }
                component.set("v.messages", msgs);
                self.cancelEdit(component);
            });
            $A.enqueueAction(action);
        };

        var uploadNext = function (i) {
            if (i >= newFiles.length) { callEdit(); return; }
            var up = component.get("c.uploadChatFile");
            up.setParams({ base64Data: newFiles[i].base64, fileName: newFiles[i].name });
            up.setCallback(self, function (r) {
                if (!component.isValid()) { return; }
                if (r.getState() !== "SUCCESS") {
                    fail("Upload failed: " + newFiles[i].name);
                    return;
                }
                uploaded.push(r.getReturnValue());
                uploadNext(i + 1);
            });
            $A.enqueueAction(up);
        };
        uploadNext(0);
    },

    // ---- pin preview now multi-attachment aware ----
    pinPreview: function (m) {
        return this.messagePreview(m);
    },

    // ---- open clicked file inside the standard viewer, swipeable across ALL files of that message ----
    openAttachmentPreview: function (component, event) {
        var el = event.currentTarget;
        var docId = el.getAttribute("data-docid");
        var re = /^[a-zA-Z0-9]{15,18}$/;
        if (!re.test(docId || "")) { return; }   // still uploading

        var all = (el.getAttribute("data-all") || "").split(",").filter(function (id) { return re.test(id); });
        if (all.indexOf(docId) === -1) { all = [docId]; }

        var openFilesEvent = $A.get("e.lightning:openFiles");
        if (!openFilesEvent) { return; }
        openFilesEvent.setParams({ recordIds: all, selectedRecordId: docId });
        openFilesEvent.fire();
    },

    // ================= COPY (Teams style) =================
    copyMessageContent: function (component, msg) {
        var self = this;
        var atts = (msg.attachments || []).filter(function (a) { return a.docId || a.localUrl; });
        var caption = msg.Message__c || "";

        // plain text message
        if (!atts.length) {
            if (!caption) { self.showToast("Nothing to copy", "info"); return; }
            self.copyToClipboard(caption, function (ok) {
                self.showToast(ok ? "Copied" : "Copy failed", ok ? "success" : "error");
            });
            return;
        }

        self.copyRichMessage(component, atts, caption);
    },

    // caption + ALL attachments in one clipboard entry
    copyRichMessage: function (component, atts, caption) {
        var self = this;
        var origin = window.location.origin;
        var base = origin + "/sfc/servlet.shepherd/document/download/";

        var esc = function (s) {
            var t = String(s == null ? "" : s);
            t = t.split("&").join("&amp;");
            t = t.split("<").join("&lt;");
            t = t.split(">").join("&gt;");
            t = t.split(String.fromCharCode(34)).join("&quot;");   // 34 = double quote
            return t;
        };

        // ---- text/plain: caption + one "name: link" line per attachment ----
        var lines = [];
        if (caption) { lines.push(caption); }
        atts.forEach(function (a) {
            if (a.docId) { lines.push(a.name + ": " + base + a.docId); }
        });
        var plain = lines.join("\n");

        var done = $A.getCallback(function (ok) {
            self.showToast(ok ? "Copied" : "Copy failed", ok ? "success" : "error");
        });

        var fallbackPlain = function () {
            self.copyToClipboard(plain, function (ok) { done(ok); });
        };

        // ---- text/html: caption, images inline (data URI), links for videos/files ----
        var htmlBlobPromise = Promise.all(atts.map(function (a) {
            return a.isImage ? self.getImageDataUrl(component, a) : Promise.resolve(null);
        })).then(function (urls) {
            var parts = [];
            if (caption) { parts.push("<p>" + esc(caption).replace(/\n/g, "<br>") + "</p>"); }
            atts.forEach(function (a, idx) {
                if (a.isImage && urls[idx]) {
                    parts.push('<p><img src="' + urls[idx] + '" alt="' + esc(a.name) + '" style="max-width:480px"></p>');
                } else if (a.docId) {
                    parts.push('<p><a href="' + base + a.docId + '">' + esc(a.name) + "</a></p>");
                } else {
                    parts.push("<p>" + esc(a.name) + "</p>");
                }
            });
            return new Blob(["<div>" + parts.join("") + "</div>"], { type: "text/html" });
        });

        var data = {
            "text/plain": new Blob([plain], { type: "text/plain" }),
            "text/html": htmlBlobPromise
        };

        // exactly one image: also offer a real image (works in Paint, image editors, etc.)
        if (atts.length === 1 && atts[0].isImage) {
            data["image/png"] = self.getImagePng(component, atts[0].localUrl, atts[0].docId);
        }

        var attempts = [data];
        if (data["image/png"]) {
            var withoutPng = Object.assign({}, data);
            delete withoutPng["image/png"];
            attempts.push(withoutPng);
        }

        var run = function (i) {
            if (!(navigator.clipboard && window.ClipboardItem) || i >= attempts.length) {
                fallbackPlain();
                return;
            }
            navigator.clipboard.write([new ClipboardItem(attempts[i])])
                .then(function () { done(true); })
                .catch(function (err) {
                    console.warn("Rich copy attempt " + i + " failed:", err && err.message);
                    run(i + 1);
                });
        };
        run(0);
    },

    // image -> data URI (null when it can't be loaded, so the HTML falls back to a link)
    getImageDataUrl: function (component, att) {
        var self = this;

        if (att.docId) {
            return new Promise(function (resolve) {
                var action = component.get("c.getImageData");
                action.setParams({
                    docId: att.docId,
                    loggedInUserId: sessionStorage.getItem("chatUserId")
                });
                action.setCallback(self, function (response) {
                    var d = response.getReturnValue();
                    if (response.getState() !== "SUCCESS" || !d) { resolve(null); return; }
                    resolve("data:" + d.mime + ";base64," + d.base64);
                });
                $A.enqueueAction(action);
            });
        }

        if (att.localUrl) {   // still uploading
            return fetch(att.localUrl)
                .then(function (r) { return r.blob(); })
                .then(function (blob) {
                    return new Promise(function (resolve) {
                        var fr = new FileReader();
                        fr.onload = function () { resolve(fr.result); };
                        fr.onerror = function () { resolve(null); };
                        fr.readAsDataURL(blob);
                    });
                })
                .catch(function () { return null; });
        }

        return Promise.resolve(null);
    },

    // ================= PASTE =================
    // removes the "name: link" lines, whatever is left is the caption
    stripAttachmentLines: function (text) {
        return (text || "").split(/\r?\n/).filter(function (line) {
            return !/\/sfc\/servlet\.shepherd\/document\/download\/[a-zA-Z0-9]{15,18}/.test(line);
        }).join("\n").trim();
    },

    // loads every pasted file link, opens the send preview with all of them and the caption filled in
    pasteFilesFromLinks: function (component, docIds, caption) {
        var self = this;

        var existing = (component.get("v.selectedFiles") || []).length;
        var room = Math.max(10 - existing, 0);
        if (docIds.length > room) {
            self.showToast("You can attach up to 10 files per message", "warning");
            docIds = docIds.slice(0, room);
        }
        if (!docIds.length) { return; }

        self.showToast("Loading " + docIds.length + " file" + (docIds.length > 1 ? "s" : "") + "...", "info");

        var files = [];
        var skipped = 0;

        var finish = function () {
            if (skipped) {
                self.showToast(skipped + " file" + (skipped > 1 ? "s" : "") +
                    " could not be pasted (too large or no access)", "warning");
            }

            if (caption) {
                var cur = (component.get("v.message") || "").trim();
                component.set("v.message", cur ? cur + " " + caption : caption);
            }
            if (files.length) { self.processFiles(component, files); }
        };

        var loadNext = function (i) {
            if (i >= docIds.length) { finish(); return; }

            var action = component.get("c.getFileData");
            action.setParams({
                docId: docIds[i],
                loggedInUserId: sessionStorage.getItem("chatUserId")
            });

            action.setCallback(self, function (response) {
                var d = response.getReturnValue();
                if (response.getState() === "SUCCESS" && d) {
                    var bin = atob(d.base64);
                    var bytes = new Uint8Array(bin.length);
                    for (var k = 0; k < bin.length; k++) { bytes[k] = bin.charCodeAt(k); }
                    files.push(new File([bytes], d.name || ("file_" + docIds[i]),
                        { type: d.mime || "application/octet-stream" }));
                } else {
                    skipped++;
                    console.error("PASTE getFileData failed:", JSON.stringify(response.getError()));
                }
                loadNext(i + 1);
            });
            $A.enqueueAction(action);
        };
        loadNext(0);
    },

    clearTray: function (component) {
        (component.get("v.selectedFiles") || []).forEach(function (f) {
            if (f.isVideo && f.previewUrl && f.previewUrl.indexOf("blob:") === 0) {
                URL.revokeObjectURL(f.previewUrl);
            }
        });
        component.set("v.selectedFiles", []);
        component.set("v.trayPreviewIndex", -1);
    },

    removeTrayFile: function (component, event) {
        var idx = parseInt(event.currentTarget.getAttribute("data-index"), 10);
        var files = (component.get("v.selectedFiles") || []).slice();
        var removed = files.splice(idx, 1)[0];
        if (removed && removed.isVideo && removed.previewUrl && removed.previewUrl.indexOf("blob:") === 0) {
            URL.revokeObjectURL(removed.previewUrl);
        }
        component.set("v.selectedFiles", files);
    },

    // Send button / Enter while the tray has files
    sendSelectedFiles: function (component) {

        if (this.isLeftGroup(component)) {
            return;
        }

        var files = component.get("v.selectedFiles") || [];
        if (!files.length) { return; }
        if (!component.get("v.selectedUser")) {
            alert("Please select user first");
            return;
        }

        var caption = (component.get("v.message") || "").trim();
        var replyTo = component.get("v.replyTo");
        var replyData = replyTo ? JSON.stringify(replyTo) : null;
        this.stopTyping(component);

        component.set("v.selectedFiles", []);
        component.set("v.trayPreviewIndex", -1);
        component.set("v.message", "");
        component.set("v.replyTo", null);          // clear the reply bar after sending

        this.sendAttachments(component, files, caption, replyData);
    },

    // upload one by one, then create ONE message (same flow as before, now lives in the child)
    sendAttachments: function (component, files, caption, replyData) {

        if (this.isLeftGroup(component)) {
            return;
        }

        var self = this;
        var senderId = sessionStorage.getItem("chatUserId");
        var selectedUser = component.get("v.selectedUser");
        if (!selectedUser) { return; }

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
            Is_Read__c: false,
            Reply_Data__c: replyData || null
        };
        this.applyAttachmentList(temp, localList);

        var msgs = component.get("v.messages") || [];
        msgs.push(temp);
        component.set("v.messages", msgs);
        this.moveUserToTop(component, receiverId);
        window.setTimeout($A.getCallback(function () {
            var body = component.find("chatBody");
            if (body && body.getElement()) {
                body.getElement().scrollTop = body.getElement().scrollHeight;
            }
        }), 50);

        var docIds = [];

        var markFailed = function (err) {
            console.log("sendAttachments failed:", JSON.stringify(err));
            if (!component.isValid()) { return; }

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
            var send = component.get(selectedUser.isGroup ? "c.sendGroupAttachmentMessage" : "c.sendAttachmentMessage");
            send.setParams(selectedUser.isGroup
                ? { senderId: senderId, groupId: receiverId, caption: caption, docIds: docIds, tempId: tempId, replyData: replyData }
                : { senderId: senderId, receiverId: receiverId, caption: caption, docIds: docIds, tempId: tempId, replyData: replyData });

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

    insertEmojiIntoEdit: function (component, emoji) {
        var root = component.getElement();
        var el = root ? root.querySelector(".editTextarea") : null;
        var text = component.get("v.editText") || "";
        var start = text.length;
        var end = text.length;

        if (el) {
            text = el.value;
            if (typeof el.selectionStart === "number") {
                start = el.selectionStart;
                end = el.selectionEnd;
            } else {
                start = end = text.length;
            }
        }

        var newText = text.substring(0, start) + emoji + text.substring(end);
        component.set("v.editText", newText);

        if (el) {
            el.value = newText;
            var pos = start + emoji.length;
            window.setTimeout(function () {
                el.focus();
                el.setSelectionRange(pos, pos);
            }, 0);
        }
    },

    prepareEditFile: function (component, file) {
        if (!file) { return; }

        var maxSize = 25 * 1024 * 1024; // 25 MB
        if (file.size > maxSize) {
            alert("File size cannot exceed 25 MB.");
            return;
        }

        var fileType = "File";
        if (file.type && file.type.indexOf("image/") === 0) {
            fileType = "Image";
        } else if (file.type && file.type.indexOf("video/") === 0) {
            fileType = "Video";
        }

        component.set("v.editFileType", fileType);
        component.set("v.editFileName", file.name);

        var reader = new FileReader();
        reader.onload = $A.getCallback(function (e) {
            var dataUrl = e.target.result;
            var base64 = dataUrl.split(",")[1];

            // wrapped object — matches what saveEditMessage expects
            component.set("v.editSelectedFile", {
                file: file,
                name: file.name,
                type: file.type,
                base64: base64
            });

            var previewUrl = null;
            if (fileType === "Image") {
                previewUrl = dataUrl;
            } else if (fileType === "Video") {
                // CSP media-src blocks data: URIs; blob: works
                previewUrl = URL.createObjectURL(file);
            }
            component.set("v.editFilePreviewUrl", previewUrl);
        });
        reader.readAsDataURL(file);
    },

    moveUserToTop: function (component, userId) {
        var users = component.get("v.users") || [];
        var index = users.findIndex(function (user) {
            return user.Id === userId;
        });

        if (index === -1) {
            return;
        }

        // same storage key the user list uses for pinned chats
        var pinned = [];
        try {
            pinned = JSON.parse(
                localStorage.getItem("chatPinned_" + sessionStorage.getItem("chatUserId")) || "[]"
            );
        } catch (e) {
            pinned = [];
        }
        if (!Array.isArray(pinned)) { pinned = []; }

        // a pinned chat keeps its place in the pinned section
        if (pinned.indexOf(userId) !== -1) {
            return;
        }

        var moved = users.splice(index, 1)[0];

        // skip over the pinned chats, then insert
        var insertAt = 0;
        while (insertAt < users.length && pinned.indexOf(users[insertAt].Id) !== -1) {
            insertAt++;
        }
        users.splice(insertAt, 0, moved);

        component.set("v.users", users);
    },

    handleFileSelect: function (component, event) {
        var files = Array.prototype.slice.call(event.target.files);
        if (!files.length) { return; }
        this.processFiles(component, files);
    },

    handleDroppedFiles: function (component, event) {
        var dt = event.dataTransfer;
        if (!dt || !dt.files || !dt.files.length) { return; }
        var files = Array.prototype.slice.call(dt.files);
        this.processFiles(component, files);
    },

    processFiles: function (component, files) {
        var self = this;
        var MAX_SIZE = 5 * 1024 * 1024;   // 5MB

        // same name + same size = same file
        var keyOf = function (f) { return (f.name || "").toLowerCase() + "|" + f.size; };

        var seen = {};
        (component.get("v.selectedFiles") || []).forEach(function (t) {
            seen[t.key || keyOf(t.file)] = true;
        });

        var validFiles = [];
        var duplicates = [];

        files.forEach(function (file) {
            var k = keyOf(file);
            if (seen[k]) { duplicates.push(file.name); return; }
            if (file.size > MAX_SIZE) {
                alert(file.name + " — file is more than 5MB.");
                return;
            }
            seen[k] = true;
            validFiles.push(file);
        });

        if (duplicates.length) {
            self.showToast(
                duplicates.length === 1
                    ? duplicates[0] + " is already added"
                    : duplicates.length + " files are already added (duplicates skipped)",
                "warning"
            );
        }

        var existingCount = (component.get("v.selectedFiles") || []).length;
        var roomLeft = Math.max(10 - existingCount, 0);
        if (validFiles.length > roomLeft) {
            alert("You can attach up to 10 files per message.");
            validFiles = validFiles.slice(0, roomLeft);
        }

        var resetInput = function () {
            var inputCmp = component.find("fileInput");
            var inputEl = inputCmp ? inputCmp.getElement() : null;
            if (inputEl) { inputEl.value = ""; }
        };

        if (!validFiles.length) { resetInput(); return; }

        var readPromises = validFiles.map(function (file) {
            return new Promise(function (resolve) {
                var reader = new FileReader();
                reader.onload = function () {
                    var mimeType = file.type || "";
                    var isVideo = mimeType.indexOf("video/") === 0;
                    resolve({
                        file: file,
                        key: keyOf(file),
                        name: file.name,
                        type: mimeType,
                        isImage: mimeType.indexOf("image/") === 0,
                        isVideo: isVideo,
                        dataUrl: reader.result,
                        base64: reader.result.split(",")[1],
                        // CSP media-src blocks data: URIs for <video>; blob: works
                        previewUrl: isVideo ? URL.createObjectURL(file) : reader.result,
                        icon: self.getFileIcon(file.name),
                        typeLabel: self.getFileTypeLabel(file.name),
                        sizeLabel: self.formatFileSize(file.size)
                    });
                };
                reader.onerror = function () { resolve(null); };
                reader.readAsDataURL(file);
            });
        });

        Promise.all(readPromises).then($A.getCallback(function (results) {
            if (!component.isValid()) { return; }
            var existing = component.get("v.selectedFiles") || [];
            component.set("v.selectedFiles", existing.concat(results.filter(Boolean)));
            resetInput();

            window.setTimeout($A.getCallback(function () {
                var input = component.find("messageInput");
                if (input && input.getElement()) { input.getElement().focus(); }
            }), 50);
        }));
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

    openFileViewer: function (component, event) {
        var docId = event.currentTarget.dataset.docid;
        if (!docId) { return; }
        var openPreview = $A.get('e.lightning:openFiles');
        openPreview.fire({
            recordIds: [docId]
        });
    },

    clearChat: function (component) {
        var selectedUser = component.get("v.selectedUser");
        if (!selectedUser || !selectedUser.Id) {
            console.error("NO SELECTED USER");
            return;
        }

        var loggedInUserId = sessionStorage.getItem("chatUserId");
        if (!loggedInUserId) {
            console.error("NO LOGGED IN USER ID");
            return;
        }

        // Close menu immediately
        component.set("v.showChatMenu", false);

        // Call NEW Apex method
        var action = component.get("c.deleteEntireChat");
        action.setParams({
            loggedInUserId: loggedInUserId,
            selectedUserId: selectedUser.Id
        });

        action.setCallback(this, function (response) {
            var state = response.getState();
            var result = response.getReturnValue();

            if (state === "SUCCESS") {
                if (result === "SUCCESS") {

                    // Clear messages from screen
                    component.set("v.messages", []);
                    component.set("v.selectedMessageId", null);

                    // SUCCESS TOAST
                    var toast = $A.get("e.force:showToast");
                    if (toast) {
                        toast.setParams({
                            title: "Success",
                            message: "Chat deleted successfully",
                            type: "success",
                            mode: "dismissible"
                        });
                        toast.fire();
                    }
                }
                else {
                    console.error("DELETE CHAT FAILED:", result);
                    var errorToast = $A.get("e.force:showToast");
                    if (errorToast) {
                        errorToast.setParams({
                            title: "Error",
                            message: result || "Unable to delete chat",
                            type: "error",
                            mode: "dismissible"
                        });
                        errorToast.fire();
                    }
                }
            }
            else {
                console.error("APEX ERROR:", response.getError());
                var apexErrorToast = $A.get("e.force:showToast");
                if (apexErrorToast) {
                    apexErrorToast.setParams({
                        title: "Error",
                        message: "Unable to delete chat",
                        type: "error",
                        mode: "dismissible"
                    });
                    apexErrorToast.fire();
                }
            }
        }
        );
        $A.enqueueAction(action);
    },

    clearBulkMessageSelection: function (component) {

        var messages = component.get("v.messages") || [];
        var updatedMessages = messages.map(function (msg) {
            var updatedMsg = Object.assign({}, msg);
            updatedMsg.bulkSelected = false
            return updatedMsg;
        });

        component.set("v.messages", updatedMessages);
    },

    toggleBulkMessageSelection: function (component, event) {
        event.stopPropagation();
        var messageId = event.currentTarget.getAttribute("data-id");
        if (!messageId) {
            console.log("NO MESSAGE ID");
            return;
        }
        var selectedIds = component.get("v.selectedMessageIds") || [];
        var messages = component.get("v.messages") || [];
        var index = selectedIds.indexOf(String(messageId));
        if (index !== -1) {
            // UNSELECT
            selectedIds.splice(index, 1);
        } else {
            // SELECT
            selectedIds.push(String(messageId));
        }
        var updatedMessages = messages.map(function (msg) {
            var copy = Object.assign({}, msg);
            copy.bulkSelected = selectedIds.indexOf(String(msg.Id)) !== -1;
            return copy;
        });
        component.set("v.selectedMessageIds", selectedIds);
        component.set("v.messages", updatedMessages);
    },

    openAttachmentNormally: function (component, event) {
        var target = event.currentTarget;
        var docId = target.getAttribute("data-docid");
        var fileName = target.getAttribute("data-filename");
        // IMAGE
        if (target.classList.contains("chatImage")) {
            var imageUrl = target.getAttribute("data-src") || target.getAttribute("src");
            if (imageUrl) {
                window.open(imageUrl, "_blank");
            }
            return;
        }
        // FILE / DOCUMENT
        if (docId) {
            var fileUrl = "/sfc/servlet.shepherd/document/download/" + docId;
            window.open(fileUrl, "_blank");
        }
    },

    toggleBulkMessageSelectionById: function (component, messageId) {
        var selectedIds = component.get("v.selectedMessageIds") || [];
        var messages = component.get("v.messages") || [];
        messageId = String(messageId);
        var index = selectedIds.indexOf(messageId);
        if (index !== -1) {
            // UNSELECT
            selectedIds.splice(index, 1);
        } else {
            // SELECT
            selectedIds.push(messageId);
        }
        var updatedMessages = messages.map(function (msg) {
            var copy = Object.assign({}, msg);
            copy.bulkSelected = selectedIds.indexOf(String(msg.Id)) !== -1;
            return copy;
        });
        component.set("v.selectedMessageIds", selectedIds);
        component.set("v.messages", updatedMessages);
    },

    openMenu: function (component, id) {
        component.set("v.openMenuMessageId", id);
        this.listenOutsideClick(component);
    },

    closeMenu: function (component) {
        this.stopListeningOutside(component);
        component.set("v.openMenuMessageId", "");
    },

    listenOutsideClick: function (component) {
        var self = this;
        this.stopListeningOutside(component);
        var handler = $A.getCallback(function (e) {
            var t = e.target;
            // clicks on the dots or inside the dropdown use their own handlers
            if (t && t.closest && (t.closest(".msgMenuPopup") || t.closest(".msgPillDots"))) { return; }
            if (component.isValid()) { self.closeMenu(component); }
        });
        component._menuOutsideHandler = handler;
        document.addEventListener("click", handler, true);
    },

    stopListeningOutside: function (component) {
        if (component._menuOutsideHandler) {
            document.removeEventListener("click", component._menuOutsideHandler, true);
            component._menuOutsideHandler = null;
        }
    },

    showToast: function (message, type) {
        var toast = $A.get("e.force:showToast");
        if (toast) {
            toast.setParams({ message: message, type: type || "info" });
            toast.fire();
        }
    },

    copyToClipboard: function (text, done) {
        var ok = false;
        try {
            var ta = document.createElement("textarea");
            ta.value = text;
            ta.style.position = "fixed";
            ta.style.top = "0";
            ta.style.left = "0";
            ta.style.opacity = "0";
            document.body.appendChild(ta);
            ta.focus();
            ta.select();
            ok = document.execCommand("copy");
            document.body.removeChild(ta);
        } catch (e) {
            console.error("COPY 6 ERROR: execCommand threw", e && e.message);
            ok = false;
        }

        if (ok) { done(true); return; }

        if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(text).then(
                $A.getCallback(function () {
                    console.log("COPY 7: navigator.clipboard OK");
                    done(true);
                }),
                $A.getCallback(function (err) {
                    console.error("COPY 7 ERROR:", err && err.name, err && err.message);
                    done(false);
                })
            );
        } else {
            console.error("COPY 7: navigator.clipboard not available");
            done(false);
        }
    },

    copyLinkFallback: function (docId, caption) {
        var self = this;
        var text = docId
            ? window.location.origin + '/sfc/servlet.shepherd/document/download/' + docId
            : caption;
        if (!text) { self.showToast("Nothing to copy", "info"); return; }
        self.copyToClipboard(text, function (ok) {
            self.showToast(ok ? "Image link copied" : "Copy failed", ok ? "success" : "error");
        });
    },

    getImagePng: function (component, previewUrl, docId) {
        var self = this;

        if (docId) {
            return new Promise(function (resolve, reject) {
                var action = component.get("c.getImageData");
                action.setParams({
                    docId: docId,
                    loggedInUserId: sessionStorage.getItem("chatUserId")
                });
                action.setCallback(self, function (response) {
                    var data = response.getReturnValue();
                    console.log("COPY 8: getImageData state =", response.getState(), "hasData =", !!data);
                    if (response.getState() !== "SUCCESS" || !data) {
                        console.error("COPY 8 ERROR getImageData:", JSON.stringify(response.getError()));
                        reject(response.getError());
                        return;
                    }
                    var bin = atob(data.base64);
                    var bytes = new Uint8Array(bin.length);
                    for (var i = 0; i < bin.length; i++) { bytes[i] = bin.charCodeAt(i); }
                    resolve(new Blob([bytes], { type: data.mime }));
                });
                $A.enqueueAction(action);
            }).then(function (blob) { return self.blobToPng(blob); });
        }

        // image still uploading: local preview URL
        return fetch(previewUrl)
            .then(function (r) { return r.blob(); })
            .then(function (blob) { return self.blobToPng(blob); });
    },

    blobToPng: function (blob) {
        if (blob.type === "image/png") { return Promise.resolve(blob); }
        return new Promise(function (resolve, reject) {
            var url = URL.createObjectURL(blob);
            var img = new Image();
            img.onload = function () {
                var canvas = document.createElement("canvas");
                canvas.width = img.naturalWidth;
                canvas.height = img.naturalHeight;
                canvas.getContext("2d").drawImage(img, 0, 0);
                URL.revokeObjectURL(url);
                canvas.toBlob(function (b) {
                    b ? resolve(b) : reject(new Error("toBlob failed"));
                }, "image/png");
            };
            img.onerror = function () {
                URL.revokeObjectURL(url);
                reject(new Error("image decode failed"));
            };
            img.src = url;
        });
    },

    pasteFileFromLink: function (component, docId) {
        var self = this;
        self.showToast("Loading file...", "info");

        var action = component.get("c.getFileData");
        action.setParams({
            docId: docId,
            loggedInUserId: sessionStorage.getItem("chatUserId")
        });

        action.setCallback(self, function (response) {
            var data = response.getReturnValue();
            console.log("PASTE 1: getFileData state =", response.getState(), "hasData =", !!data);
            if (response.getState() !== "SUCCESS" || !data) {
                var errs = response.getError();
                console.error("PASTE ERROR getFileData:", JSON.stringify(errs));
                var txt = (errs && errs[0] && errs[0].message) ? errs[0].message : "no data returned";
                self.showToast("Could not load this file: " + txt, "error");
                return;
            }
            var bin = atob(data.base64);
            var bytes = new Uint8Array(bin.length);
            for (var i = 0; i < bin.length; i++) { bytes[i] = bin.charCodeAt(i); }
            var file = new File([bytes], data.name || ("file_" + docId),
                { type: data.mime || "application/octet-stream" });
            self.processFiles(component, [file]);
        });
        $A.enqueueAction(action);
    },

    scrollToBottom: function (component) {
        var body = component.find("chatBody");
        if (!body || !body.getElement()) { return; }
        var el = body.getElement();
        el.scrollTo({ top: el.scrollHeight, behavior: "smooth" });
        component.set("v.showScrollDown", false);
    },

    reactToMessage: function (component, messageId, emoji) {
        var me = sessionStorage.getItem("chatUserId");
        if (!messageId || !emoji || !me) { return; }
        var self = this;

        var action = component.get("c.reactToMessage");
        action.setParams({ messageId: messageId, loggedInUserId: me, emoji: emoji });

        action.setCallback(this, function (response) {
            var raw = response.getReturnValue() || "";

            if (response.getState() === "SUCCESS" && raw.indexOf("SUCCESS|") === 0) {
                var json = raw.substring(8);
                var msgs = component.get("v.messages") || [];
                for (var i = 0; i < msgs.length; i++) {
                    if (msgs[i].Id === messageId) {
                        msgs[i] = Object.assign({}, msgs[i], {
                            Reactions__c: json || null,
                            reactionList: self.buildReactionList(component, json)
                        });
                        break;
                    }
                }
                component.set("v.messages", msgs);
            } else {
                console.error("REACT FAILED:", raw, JSON.stringify(response.getError()));
                self.showToast("Could not add reaction", "error");
            }
        });
        $A.enqueueAction(action);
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

    togglePin: function (component, msgId) {
        var self = this;
        if (!msgId) { console.error("PIN: no message id"); return; }
        if (String(msgId).indexOf("TEMP_") === 0) {
            self.showToast("Please wait until the message is sent", "info");
            return;
        }

        var msgs = component.get("v.messages") || [];
        var msg = msgs.find(function (m) { return m.Id === msgId; });
        if (!msg) { console.error("PIN: message not found", msgId); return; }
        var pin = !msg.Is_Pinned__c;

        var action = component.get("c.setPinState");
        if (!action) { console.error("PIN: Apex method not found"); return; }

        action.setParams({
            messageId: msgId,
            loggedInUserId: sessionStorage.getItem("chatUserId"),
            pin: pin
        });

        action.setCallback(self, function (response) {
            if (response.getState() !== "SUCCESS" || response.getReturnValue() !== "SUCCESS") {
                var err = response.getError();
                self.showToast("Pin failed: " + (err && err[0] ? err[0].message : response.getReturnValue()), "error");
                return;
            }
            var nowIso = new Date().toISOString();
            var updated = (component.get("v.messages") || []).map(function (m) {
                return m.Id === msgId
                    ? Object.assign({}, m, { Is_Pinned__c: pin, Pinned_Time__c: pin ? nowIso : null })
                    : m;
            });
            component.set("v.messages", updated);
            self.refreshPinned(component);
            self.showToast(pin ? "Message pinned" : "Message unpinned", "success");
        });
        $A.enqueueAction(action);
    },

    refreshPinned: function (component) {
        if (!component.isValid()) { return; }
        var self = this;

        var list = (component.get("v.messages") || []).filter(function (m) {
            return m.Is_Pinned__c && !m.Is_Deleted__c;
        });
        list.sort(function (a, b) {
            return new Date(b.Pinned_Time__c || 0) - new Date(a.Pinned_Time__c || 0);
        });

        var items = list.map(function (m) {
            return { Id: m.Id, preview: self.pinPreview(m) };
        });

        var idx = component.get("v.pinnedIndex") || 0;
        if (idx >= items.length) { idx = 0; }

        component.set("v.pinnedList", items);
        component.set("v.pinnedIndex", idx);
        component.set("v.pinnedCurrent", items.length ? items[idx] : null);
        component.set("v.pinnedLabel", items.length > 1
            ? "Pinned message " + (idx + 1) + " of " + items.length
            : "Pinned message");
    },

    jumpToPinned: function (component) {
        var list = component.get("v.pinnedList") || [];
        if (!list.length) { return; }

        var idx = component.get("v.pinnedIndex") || 0;
        if (idx >= list.length) { idx = 0; }
        var target = list[idx];

        var root = component.getElement();
        var row = root ? root.querySelector('[data-rowid="' + target.Id + '"]') : null;
        if (row) {
            row.scrollIntoView({ behavior: "smooth", block: "center" });
            row.classList.add("pinFlash");
            window.setTimeout(function () { row.classList.remove("pinFlash"); }, 1600);
        }

        // next click goes to the next pinned message
        var next = (idx + 1) % list.length;
        component.set("v.pinnedIndex", next);
        component.set("v.pinnedCurrent", list[next]);
        component.set("v.pinnedLabel", list.length > 1
            ? "Pinned message " + (next + 1) + " of " + list.length
            : "Pinned message");
    },

    startPinPolling: function (component) {
        var self = this;
        if (component._pinTimer) { return; }

        component._pinTimer = window.setInterval($A.getCallback(function () {
            if (!component.isValid()) {
                window.clearInterval(component._pinTimer);
                component._pinTimer = null;
                return;
            }
            if (document.hidden) { return; }   // don't poll in background tabs
            self.pollPinned(component);
        }), 4000);
    },

    pollPinned: function (component) {
        var self = this;
        var selected = component.get("v.selectedUser");
        var me = sessionStorage.getItem("chatUserId");
        if (selected && selected.isGroup && selected.isLeft) { return; }
        if (component._pinPolling) { return; }   // previous call still running
        component._pinPolling = true;

        var action = component.get("c.fetchPinnedMessages");
        action.setParams({ userId: me, otherUserId: selected.Id });

        action.setCallback(self, function (response) {
            component._pinPolling = false;
            if (!component.isValid() || response.getState() !== "SUCCESS") { return; }

            var pinnedMap = {};
            (response.getReturnValue() || []).forEach(function (r) {
                pinnedMap[r.Id] = r.Pinned_Time__c || true;
            });

            var changed = false;
            var updated = (component.get("v.messages") || []).map(function (m) {
                var shouldBePinned = !!pinnedMap[m.Id];
                if (shouldBePinned !== !!m.Is_Pinned__c) {
                    changed = true;
                    return Object.assign({}, m, {
                        Is_Pinned__c: shouldBePinned,
                        Pinned_Time__c: shouldBePinned ? pinnedMap[m.Id] : null
                    });
                }
                return m;
            });

            // only write when something changed, so no extra rerenders
            if (changed) {
                component.set("v.messages", updated);
                self.refreshPinned(component);
            }
        });
        $A.enqueueAction(action);
    },

    // Midnight pachhi "Today" -> "Yesterday" automatically badle e mate
    startDayWatcher: function (component) {
        var self = this;
        if (component._dayTimer) { return; }

        component._dayTimer = window.setInterval($A.getCallback(function () {
            if (!component.isValid()) {
                window.clearInterval(component._dayTimer);
                component._dayTimer = null;
                return;
            }
            self.buildDateLabels(component);
        }), 1000);
    },

    dateSignature: function (component) {
        var list = component.get("v.messages") || [];
        var tz = null;
        try { tz = $A.get("$Locale.timezone"); } catch (e) { tz = null; }
        var dayKey = this.dtDayNumber(this.dtGetParts(new Date(), tz));
        var first = list.length ? list[0].Id : "";
        var last = list.length ? list[list.length - 1].Id : "";
        return list.length + "|" + first + "|" + last + "|" + dayKey;
    },

    buildDateLabels: function (component) {
        if (!component.isValid()) { return; }

        var root = component.getElement();
        if (!root) { return; }

        var list = component.get("v.messages") || [];
        var selUser = component.get("v.selectedUser");
        var selId = selUser ? selUser.Id : null;
        var tz = null;
        try { tz = $A.get("$Locale.timezone"); } catch (e) { tz = null; }

        // messageId -> label (fakt din na pehla message mate)
        var labelById = {};
        var prevDay = null;

        for (var i = 0; i < list.length; i++) {
            var d = this.dtToDate(this.dtGetMsgDateRaw(list[i], selId));
            if (d) {
                var p = this.dtGetParts(d, tz);
                var day = this.dtDayNumber(p);
                if (day !== prevDay) {
                    labelById[list[i].Id] = this.dtGetDayLabel(p, tz);
                }
                prevDay = day;
            } else {
                prevDay = null;
            }
        }

        // DOM rows ne Id thi match karo (index thi nahi)
        var rows = root.querySelectorAll(".chatBody .messageSelectRow");
        for (var r = 0; r < rows.length; r++) {
            var id = rows[r].getAttribute("data-rowid");
            var expected = labelById[id] || "";
            var current = rows[r].getAttribute("data-datelabel") || "";
            if (expected !== current) {
                if (expected) {
                    rows[r].setAttribute("data-datelabel", expected);
                } else {
                    rows[r].removeAttribute("data-datelabel");
                }
            }
        }
    },

    // Rows ni upar data-datelabel attribute set kare chhe. v.messages ne touch nathi karto.
    applyDateLabels: function (component, labels) {
        [0, 120].forEach(function (delay) {
            window.setTimeout($A.getCallback(function () {
                if (!component.isValid()) { return; }
                var root = component.getElement();
                if (!root) { return; }
                var rows = root.querySelectorAll(".chatBody .messageSelectRow");
                for (var i = 0; i < rows.length; i++) {
                    if (labels[i]) {
                        rows[i].setAttribute("data-datelabel", labels[i]);
                    } else {
                        rows[i].removeAttribute("data-datelabel");
                    }
                }
                component._dateRows = rows.length;
            }), delay);
        });
    },

    dtGetMsgDateRaw: function (msg, selectedUserId) {
        if (!msg) { return null; }
        var isReceived = selectedUserId && String(msg.Sender__c) === String(selectedUserId);
        return isReceived
            ? (msg.CreatedDate || msg.Sent_Time__c)
            : (msg.Sent_Time__c || msg.CreatedDate);
    },

    dtToDate: function (raw) {
        if (!raw) { return null; }
        var d;
        if (raw instanceof Date) {
            d = raw;
        } else if (typeof raw === "string" && /^\d+$/.test(raw)) {
            d = new Date(Number(raw));
        } else {
            d = new Date(raw);
        }
        return isNaN(d.getTime()) ? null : d;
    },

    dtGetParts: function (date, tz) {
        var opts = {
            year: "numeric", month: "2-digit", day: "2-digit",
            hour: "2-digit", minute: "2-digit", hour12: false,
            weekday: "long"
        };
        var formatter;
        try {
            if (tz) { opts.timeZone = tz; }
            formatter = new Intl.DateTimeFormat("en-US", opts);
        } catch (e) {
            delete opts.timeZone;
            formatter = new Intl.DateTimeFormat("en-US", opts);
        }
        var out = {};
        formatter.formatToParts(date).forEach(function (part) {
            out[part.type] = part.value;
        });
        return {
            year: parseInt(out.year, 10),
            month: parseInt(out.month, 10),
            day: parseInt(out.day, 10),
            weekday: out.weekday
        };
    },

    dtDayNumber: function (p) {
        return Math.floor(Date.UTC(p.year, p.month - 1, p.day) / 86400000);
    },

    dtGetDayLabel: function (p, tz) {
        var today = this.dtGetParts(new Date(), tz);
        var diff = this.dtDayNumber(today) - this.dtDayNumber(p);
        if (diff <= 0) { return "Today"; }
        if (diff === 1) { return "Yesterday"; }
        if (diff <= 6) { return p.weekday; }

        var months = ["January", "February", "March", "April", "May", "June", "July",
            "August", "September", "October", "November", "December"];
        var label = (p.day < 10 ? "0" : "") + p.day + " " + months[p.month - 1];
        if (p.year !== today.year) {
            label += " " + p.year;
        }
        return label;
    },

    // true only if: I am the sender + message is not deleted + sent today
    canDeleteForEveryone: function (component, msg) {
        var me = sessionStorage.getItem("chatUserId");
        if (!msg || msg.Is_Deleted__c || String(msg.Sender__c) !== String(me)) {
            return false;
        }

        var d = this.dtToDate(msg.Sent_Time__c || msg.CreatedDate);
        if (!d) { return false; }

        var tz = null;
        try { tz = $A.get("$Locale.timezone"); } catch (e) { tz = null; }

        var msgDay = this.dtDayNumber(this.dtGetParts(d, tz));
        var today = this.dtDayNumber(this.dtGetParts(new Date(), tz));
        return msgDay === today;
    },

    openMessageSearch: function (component) {
        var u = component.get("v.selectedUser");
        component._searchUserId = u ? u.Id : null;
        component.set("v.showMessageSearch", true);

        // already khuli hoy to pachho focus
        window.setTimeout($A.getCallback(function () {
            var s = component.find("msgSearch");
            if (s && s.isValid()) { s.focusInput(); }
        }), 100);
    },

    closeMessageSearch: function (component) {
        component._searchState = null;
        component.set("v.showMessageSearch", false);
        this.clearSearchHighlight(component);
    },

    buildSearchRegex: function (query, caseSensitive) {
        var esc = query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        return new RegExp(esc, caseSensitive ? "g" : "gi");
    },

    applySearchHighlight: function (component, opts) {
        var self = this;
        component._searchState = opts;
        this.clearSearchHighlight(component);

        var query = (opts.query || "").trim();
        var ids = opts.matchIds || [];
        var root = component.getElement();
        if (!query || !ids.length || !root) { return; }

        var rx = this.buildSearchRegex(query, opts.caseSensitive);
        var marks = [];
        var activeRow = null;

        ids.forEach(function (id) {
            var row = root.querySelector('.chatBody .messageSelectRow[data-rowid="' + id + '"]');
            if (!row) { return; }

            var isActive = (id === opts.activeId);
            var targets = row.querySelectorAll(".messageText, .imageCaption, .fileCardName");
            for (var t = 0; t < targets.length; t++) {
                self.highlightTextNodes(targets[t], rx, marks, isActive);
            }

            if (isActive) {
                row.setAttribute("data-searchactive", "true");
                activeRow = row;
            }
        });

        component._searchMarks = marks;

        if (opts.scroll && activeRow) {
            activeRow.scrollIntoView({ behavior: "smooth", block: "center" });
        }
    },

    // Original text node ne delete nathi karta, side ma rakhi ne pachho mukiye chhiye,
    // jethi Aura nu rerender tootе nahi.
    highlightTextNodes: function (el, rx, marks, isActive) {
        var nodes = Array.prototype.slice.call(el.childNodes);

        nodes.forEach(function (node) {
            if (node.nodeType !== 3) { return; }

            var text = node.nodeValue;
            rx.lastIndex = 0;
            if (!rx.test(text)) { return; }
            rx.lastIndex = 0;

            var frag = document.createDocumentFragment();
            var created = [];
            var last = 0;
            var m;

            while ((m = rx.exec(text)) !== null) {
                if (m[0].length === 0) { rx.lastIndex++; continue; }

                if (m.index > last) {
                    var before = document.createTextNode(text.substring(last, m.index));
                    frag.appendChild(before);
                    created.push(before);
                }

                var mk = document.createElement("mark");
                mk.className = isActive ? "chatSearchMark chatSearchMarkActive" : "chatSearchMark";
                mk.textContent = m[0];
                frag.appendChild(mk);
                created.push(mk);

                last = m.index + m[0].length;
            }

            if (last < text.length) {
                var after = document.createTextNode(text.substring(last));
                frag.appendChild(after);
                created.push(after);
            }

            if (!created.length || !node.parentNode) { return; }

            node.parentNode.insertBefore(frag, node);
            node.parentNode.removeChild(node);
            marks.push({ orig: node, nodes: created });
        });
    },

    clearSearchHighlight: function (component) {
        var marks = component._searchMarks || [];

        marks.forEach(function (rec) {
            var first = rec.nodes[0];
            if (first && first.parentNode) {
                first.parentNode.insertBefore(rec.orig, first);
            }
            rec.nodes.forEach(function (n) {
                if (n.parentNode) { n.parentNode.removeChild(n); }
            });
        });
        component._searchMarks = [];

        var root = component.getElement();
        if (root) {
            var active = root.querySelectorAll("[data-searchactive]");
            for (var i = 0; i < active.length; i++) {
                active[i].removeAttribute("data-searchactive");
            }
        }
    },

    // messages rerender thaya pachhi last known search state pachho lagavo (scroll vagar)
    reapplySearchHighlight: function (component) {
        var self = this;
        if (!component._searchState || !component.get("v.showMessageSearch")) { return; }

        window.setTimeout($A.getCallback(function () {
            if (!component.isValid() || !component._searchState) { return; }
            self.applySearchHighlight(component, Object.assign({}, component._searchState, { scroll: false }));
        }), 80);
    },

    // ChatSearch na matchIds ne forward list ma convert kare chhe; query khali hoy to badha users
    applyForwardSearch: function (component, query, matchIds) {
        var all = component.get("v.forwardAllUsers") || [];

        if (!(query || "").trim()) {
            component.set("v.forwardUsers", all);
            return;
        }

        var byId = {};
        all.forEach(function (u) { byId[String(u.Id)] = u; });

        var results = [];
        matchIds.forEach(function (id) {
            if (byId[id]) { results.push(byId[id]); }
        });

        component.set("v.forwardUsers", results);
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
        msg.gridClass = views.length > 1 ? 'multi' : 'single';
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

    formatReplyTime: function (raw) {
        if (!raw) { return ""; }
        var d = new Date(/^\d+$/.test(String(raw)) ? Number(raw) : raw);
        if (isNaN(d.getTime())) { return ""; }
        return d.toLocaleDateString("en-US") + " " +
            d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", hour12: true });
    },

    buildReplyInfo: function (json) {
        if (!json) { return null; }
        try {
            var o = JSON.parse(json);
            if (!o || !o.id) { return null; }
            return { id: o.id, name: o.name || "", text: o.text || "", timeLabel: this.formatReplyTime(o.time) };
        } catch (e) {
            return null;
        }
    },

    // messages (loaded / received / sent) ma Reply_Data__c parthi replyInfo banave chhe
    ensureReplyInfo: function (component) {
        var self = this;
        var msgs = component.get("v.messages") || [];
        var changed = false;

        var updated = msgs.map(function (m) {
            var rsrc = m.Reply_Data__c || null;
            if ((m.replySrc || null) === rsrc) { return m; }
            changed = true;

            var info = self.buildReplyInfo(rsrc);
            if (info && !info.timeLabel) {
                var orig = msgs.find(function (x) { return x.Id === info.id; });
                var ot = orig && (orig.Sent_Time__c || orig.CreatedDate);
                if (ot) { info.timeLabel = self.formatReplyTime(ot); }
            }
            return Object.assign({}, m, { replySrc: rsrc, replyInfo: info });
        });

        if (changed) { component.set("v.messages", updated); }
    },

    nameOfUser: function (component, id) {
        var users = component.get("v.users") || [];
        for (var i = 0; i < users.length; i++) {
            if (users[i].Id === id && !users[i].isGroup) { return users[i].Full_Name__c; }
        }
        return "";
    },

    ensureSenderNames: function (component) {
        var sel = component.get("v.selectedUser");
        if (!sel || !sel.isGroup) { return; }

        var self = this;
        var me = sessionStorage.getItem("chatUserId");

        // id -> { name, online }, built once
        var info = {};
        (component.get("v.users") || []).forEach(function (u) {
            if (!u.isGroup) { info[u.Id] = { name: u.Full_Name__c, online: u.Online_Status__c === true }; }
        });
        if (!Object.keys(info).length) { return; }

        var prev = null;
        var changed = false;

        var updated = (component.get("v.messages") || []).map(function (m) {
            var isSystem = m.Is_System__c === true;
            var senderId = String(m.Sender__c || "");
            var incoming = !isSystem && senderId !== String(me || "");

            var d = self.dtToDate(self.dtGetMsgDateRaw(m, null));
            var t = d ? d.getTime() : 0;
            var sameRun = !!prev && prev.sender === senderId && (t - prev.t) >= 0 && (t - prev.t) < 5 * 60 * 1000;

            var who = info[m.Sender__c] || { name: m.senderName || "", online: false };

            var f = {
                isGroupIncoming: incoming,
                showSenderHeader: incoming && !sameRun,
                senderName: incoming ? who.name : "",
                senderInitials: incoming ? self.initialsOf(who.name) : "",
                senderColor: incoming ? self.colorFor(m.Sender__c) : "",
                senderOnline: incoming ? who.online : false
            };
            prev = isSystem ? null : { sender: senderId, t: t };

            var same = Object.keys(f).every(function (k) { return m[k] === f[k]; });
            if (same) { return m; }
            changed = true;
            return Object.assign({}, m, f);
        });

        if (changed) { component.set("v.messages", updated); }
    },

    isLeftGroup: function (component) {
        var selectedUser = component.get("v.selectedUser");
        return !!(
            selectedUser &&
            selectedUser.isGroup &&
            selectedUser.isLeft
        );
    },

    initialsOf: function (name) {
        var parts = (name || "").trim().split(" ");
        var out = "";
        for (var i = 0; i < parts.length && i < 2; i++) { out += parts[i].charAt(0).toUpperCase(); }
        return out;
    },

    // stable color per sender (same person = same color everywhere)
    colorFor: function (key) {
        var palette = ["#5b5fc7", "#c239b3", "#0f6cbd", "#107c10", "#ca5010", "#8764b8", "#038387", "#b4262b"];
        var s = String(key || "");
        var h = 0;
        for (var i = 0; i < s.length; i++) { h = (h * 31 + s.charCodeAt(i)) % 100000; }
        return palette[h % palette.length];
    },

    // group ticks: compare each of MY messages with the "everyone has it" thresholds
    applyTicks: function (component) {
        var sel = component.get("v.selectedUser");
        if (!sel || !sel.isGroup) { return; }
        var self = this;
        var me = sessionStorage.getItem("chatUserId");
        var rec = component.get("v.groupReceipts") || {};
        var changed = false;

        var updated = (component.get("v.messages") || []).map(function (m) {
            if (m.Is_System__c || String(m.Sender__c) !== String(me)) { return m; }

            var state = "sent";
            if (!m.isUploading) {
                var d = self.dtToDate(self.dtGetMsgDateRaw(m, null));
                var t = d ? d.getTime() : 0;
                if (t && rec.readAll != null && t <= rec.readAll) { state = "read"; }
                else if (t && rec.deliveredAll != null && t <= rec.deliveredAll) { state = "delivered"; }
            }
            if (m.tickState === state) { return m; }
            changed = true;
            return Object.assign({}, m, { tickState: state });
        });

        if (changed) { component.set("v.messages", updated); }
    },
    MENTION_OPEN: "\u2063",    // invisible markers saved around a mention
    MENTION_CLOSE: "\u2064",

    niceName: function (n) {
        return (n || "").replace(/(^|\s)(\S)/g, function (m, a, b) { return a + b.toUpperCase(); });
    },

    // text -> { has: true/false, parts: [{ text, mention }] }
    splitMentions: function (text) {
        var src = text || "";
        var strip = function (s) { return s.replace(/[\u2063\u2064]/g, ""); };
        var re = /\u2063([^\u2063\u2064]*)\u2064/g;
        var parts = [];
        var last = 0;
        var has = false;
        var m;

        while ((m = re.exec(src)) !== null) {
            if (m.index > last) { parts.push({ text: strip(src.substring(last, m.index)), mention: false }); }
            parts.push({ text: m[1], mention: true });
            has = true;
            last = m.index + m[0].length;
        }
        if (last < src.length) { parts.push({ text: strip(src.substring(last)), mention: false }); }
        return { has: has, parts: parts };
    },

    // builds msg.hasMention / msg.messageParts for the bubble (same pattern as ensureReplyInfo)
    ensureMentionParts: function (component) {
        var self = this;
        var msgs = component.get("v.messages") || [];
        var changed = false;

        var updated = msgs.map(function (m) {
            var src = m.Message__c || "";
            if (m.mentionSrc === src) { return m; }
            changed = true;
            var r = self.splitMentions(src);
            return Object.assign({}, m, {
                mentionSrc: src,
                hasMention: r.has,
                messageParts: r.has ? r.parts : null
            });
        });

        if (changed) { component.set("v.messages", updated); }
    },

    // ids of the people who are "in this chat"
    memberIdsFor: function (component) {
        var sel = component.get("v.selectedUser");
        if (!sel) { return []; }
        if (!sel.isGroup) { return [sel.Id]; }

        var cache = component._groupMembers || {};
        if (cache[sel.Id]) { return cache[sel.Id]; }

        // fallback: everyone who has written in this group
        var ids = [];
        (component.get("v.messages") || []).forEach(function (m) {
            if (m.Sender__c && ids.indexOf(m.Sender__c) === -1) { ids.push(m.Sender__c); }
        });
        return ids;
    },

    loadGroupMembers: function (component) {
        var sel = component.get("v.selectedUser");
        if (!sel || !sel.isGroup || sel.isLeft) { return; }

        var action = component.get("c.getGroupMemberIds");
        if (!action) { return; }

        var gid = sel.Id;
        action.setParams({ groupId: gid, userId: sessionStorage.getItem("chatUserId") });
        action.setCallback(this, function (r) {
            if (!component.isValid() || r.getState() !== "SUCCESS") { return; }
            var cache = component._groupMembers || (component._groupMembers = {});
            cache[gid] = r.getReturnValue() || [];
        });
        $A.enqueueAction(action);
    },

    buildMentionOptions: function (component, query) {
        var self = this;
        var me = sessionStorage.getItem("chatUserId");
        var sel = component.get("v.selectedUser");
        if (!sel) { return []; }

        var isGroup = !!sel.isGroup;
        var memberIds = this.memberIdsFor(component);

        var people = (component.get("v.users") || []).filter(function (u) {
            return !u.isGroup && u.Id !== me &&
                (u.Full_Name__c || "").toLowerCase().indexOf(query) !== -1;
        });

        var rank = function (u) { return (u.Full_Name__c || "").toLowerCase().indexOf(query) === 0 ? 0 : 1; };
        var byRank = function (a, b) { return rank(a) - rank(b); };

        var inChat = people.filter(function (u) { return memberIds.indexOf(u.Id) !== -1; }).sort(byRank);
        var others = people.filter(function (u) { return memberIds.indexOf(u.Id) === -1; }).sort(byRank);

        var out = [];
        var add = function (list, header) {
            list.forEach(function (u, i) {
                out.push({
                    key: u.Id,
                    name: self.niceName(u.Full_Name__c),
                    Initials: u.Initials || self.initialsOf(u.Full_Name__c),
                    isEveryone: false,
                    headerText: i === 0 ? header : ""
                });
            });
        };

        var expanded = !!component._mentionOthers || query.length > 0;

        var expanded = !!component._mentionOthers || query.length > 0;

        // 1) first section is always titled "Suggestions"
        add(inChat, "Suggestions");

        // 2) everyone: no header of its own, so it follows the users directly (groups only)
        if (isGroup && "everyone".indexOf(query) !== -1) {
            out.push({ key: "everyone", name: "everyone", Initials: "", isEveryone: true, headerText: "" });
        }

        if (expanded) {
            add(others, isGroup ? "Not in this group" : "Other people");
        } else if (others.length) {
            out.push({
                key: "__others",
                name: isGroup ? "Add people outside this group" : "Add someone to mention",
                Initials: "+",
                isEveryone: false,
                isAction: true,
                headerText: ""
            });
        }
        return out;
    },

    // looks at the text before the cursor; opens the list when it ends with "@something"
    updateMentions: function (component, el) {
        var val = el.value || "";
        var pos = (typeof el.selectionStart === "number") ? el.selectionStart : val.length;
        var before = val.substring(0, pos);

        var m = /(^|\s)@([^@\s][^@]{0,29})?$/.exec(before);
        if (!m) { this.closeMention(component); return; }

        var typed = m[2] || "";
        var options = this.buildMentionOptions(component, typed.toLowerCase());
        if (!options.length) { this.closeMention(component); return; }

        component._mentionStart = before.length - typed.length - 1;   // position of "@"
        component._mentionEnd = pos;

        component.set("v.mentionOptions", options);
        component.set("v.mentionIndex", -1);      // nothing pre-selected
        component.set("v.showMentionList", true);
    },

    selectMention: function (component, key) {

        if (key === "__others") {
            component._mentionOthers = true;
            var c0 = component.find("messageInput");
            var el0 = c0 ? c0.getElement() : null;
            if (el0) { this.updateMentions(component, el0); }
            return;
        }

        var self = this;
        var name;

        if (key === "everyone") {
            name = "everyone";
        } else {
            var user = (component.get("v.users") || []).find(function (u) { return u.Id === key; });
            if (!user) { this.closeMention(component); return; }
            name = this.niceName(user.Full_Name__c);
        }

        var cmp = component.find("messageInput");
        var el = cmp ? cmp.getElement() : null;
        var val = el ? el.value : (component.get("v.message") || "");

        var start = component._mentionStart;
        var end = component._mentionEnd;
        if (typeof start !== "number" || typeof end !== "number") { this.closeMention(component); return; }

        // the "@" and the typed letters are replaced by the name only
        var insert = this.MENTION_OPEN + name + this.MENTION_CLOSE + " ";
        var newText = val.substring(0, start) + insert + val.substring(end);
        var pos = start + insert.length;

        component.set("v.message", newText);
        this.closeMention(component);

        window.setTimeout($A.getCallback(function () {
            var c = component.find("messageInput");
            var input = c ? c.getElement() : null;
            if (input) {
                input.value = newText;
                input.focus();
                input.setSelectionRange(pos, pos);
            }
            self.syncMentionMirror(component);
        }), 0);
    },

    closeMention: function (component) {
        if (!component.isValid()) { return; }
        if (component.get("v.showMentionList")) { component.set("v.showMentionList", false); }
        component.set("v.mentionOptions", []);
        component._mentionStart = null;
        component._mentionEnd = null;
        component._mentionOthers = false;
    },

    scrollMentionActive: function (component) {
        window.setTimeout(function () {
            var root = component.getElement();
            var el = root ? root.querySelector(".mentionItemActive") : null;
            if (el && el.scrollIntoView) { el.scrollIntoView({ block: "nearest" }); }
        }, 0);
    },

    // Backspace directly after a mention removes the whole mention
    deleteMentionBefore: function (component, event) {
        var el = event.target;
        if (!el || el.selectionStart !== el.selectionEnd) { return false; }

        var pos = el.selectionStart;
        var val = el.value || "";
        if (val.charAt(pos - 1) !== this.MENTION_CLOSE) { return false; }

        var open = val.lastIndexOf(this.MENTION_OPEN, pos - 1);
        if (open === -1) { return false; }

        event.preventDefault();
        var newVal = val.substring(0, open) + val.substring(pos);
        el.value = newVal;
        el.setSelectionRange(open, open);
        component.set("v.message", newVal);
        this.syncMentionMirror(component);
        return true;
    },

    // draws the coloured text layer on top of the input while the message contains a mention
    syncMentionMirror: function (component) {
        if (!component.isValid()) { return; }
        var root = component.getElement();
        var wrap = root ? root.querySelector(".messageInputWrap") : null;
        if (!wrap) { return; }

        var input = wrap.querySelector(".messageInputBox");
        var box = wrap.querySelector(".mentionMirror");
        var mirror = wrap.querySelector(".mentionMirrorText");
        if (!input || !box || !mirror) { return; }

        while (mirror.firstChild) { mirror.removeChild(mirror.firstChild); }

        var r = this.splitMentions(component.get("v.message") || "");
        if (!r.has) { wrap.classList.remove("hasMention"); return; }
        wrap.classList.add("hasMention");

        // copy the input's text metrics so both layers line up exactly
        var cs = window.getComputedStyle(input);
        box.style.fontFamily = cs.fontFamily;
        box.style.fontSize = cs.fontSize;
        box.style.fontWeight = cs.fontWeight;
        box.style.letterSpacing = cs.letterSpacing;
        box.style.paddingLeft = cs.paddingLeft;
        box.style.paddingRight = cs.paddingRight;

        r.parts.forEach(function (p) {
            var s = document.createElement("span");
            if (p.mention) { s.className = "mentionMirrorTag"; }
            s.textContent = p.text;
            mirror.appendChild(s);
        });

        var shift = function () { mirror.style.transform = "translateX(" + (-input.scrollLeft) + "px)"; };
        shift();
        window.setTimeout(shift, 0);
    },

    // marks rows whose text is really cut by the line clamp, so "Read more" shows only there
    markOverflow: function (component) {
        if (!component.isValid()) { return; }
        var root = component.getElement();
        var body = root ? root.querySelector(".chatBody") : null;
        if (!body) { return; }

        // chat area width changes (info panel open/close, window resize) -> measure again
        if (window.ResizeObserver && component._roEl !== body) {
            var self = this;
            if (component._ro) { component._ro.disconnect(); }
            component._ro = new ResizeObserver($A.getCallback(function () {
                window.clearTimeout(component._roTimer);
                component._roTimer = window.setTimeout($A.getCallback(function () {
                    if (component.isValid()) { self.markOverflow(component); }
                }), 60);
            }));
            component._ro.observe(body);
            component._roEl = body;
        }

        var rows = body.querySelectorAll(".messageSelectRow");
        for (var i = 0; i < rows.length; i++) {
            var t = rows[i].querySelector(".messageClamp");
            var over = !!t && (t.scrollHeight - t.clientHeight) > 1;
            if (over) { rows[i].setAttribute("data-clamped", "true"); }
            else { rows[i].removeAttribute("data-clamped"); }
        }
    },

    refreshMessageInfo: function (component) {
        if (!component.get("v.showMessageInfo")) { return; }
        var info = component.find("msgInfo");
        if (info && info.isValid && info.isValid()) { info.reload(); }
    },
})