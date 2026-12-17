({
    startTimer: function (component) {
        this.clearTimer(component);

        var duration = parseInt(component.get("v.duration"), 10);
        if (!duration || duration <= 0 || component._hovered) { return; }

        var self = this;
        component._hideTimer = window.setTimeout($A.getCallback(function () {
            if (component.isValid()) {
                self.dismiss(component);
            }
        }), duration);
    },

    clearTimer: function (component) {
        if (component._hideTimer) {
            window.clearTimeout(component._hideTimer);
            component._hideTimer = null;
        }
    },

    dismiss: function (component) {
        if (!component.isValid() || component.get("v.isLeaving")) { return; }

        this.clearTimer(component);
        component.set("v.isLeaving", true);

        window.setTimeout($A.getCallback(function () {
            if (component.isValid()) {
                component.destroy();
            }
        }), 260);
    },

    sendReply: function (component) {
        var self = this;
        var message = (component.get("v.replyText") || "").trim();
        var senderId = sessionStorage.getItem("chatUserId");
        var isGroup = component.get("v.isGroup") === true;
        var targetId = isGroup ? component.get("v.groupId") : component.get("v.targetId");

        if (!message || !targetId || !senderId) { return; }
        if (component.get("v.isSendingReply")) { return; }
        component.set("v.isSendingReply", true);

        var tempId = "TEMP_" + Date.now();
        var action;

        if (isGroup) {
            action = component.get("c.sendGroupMessage");
            action.setParams({
                senderId: senderId,
                groupId: targetId,
                message: message,
                tempId: tempId,
                replyData: null
            });
        } else {
            action = component.get("c.sendMessage");
            action.setParams({
                senderId: senderId,
                receiverId: targetId,
                message: message,
                tempId: tempId
            });
        }

        action.setCallback(this, function (response) {
            if (!component.isValid()) { return; }
            component.set("v.isSendingReply", false);

            if (response.getState() === "SUCCESS") {
                component.set("v.replyText", "");
                self.dismiss(component);
            } else {
                console.error("Notification reply failed:", JSON.stringify(response.getError()));
                var t = $A.get("e.force:showToast");
                if (t) { t.setParams({ message: "Could not send reply", type: "error" }); t.fire(); }
            }
        });
        $A.enqueueAction(action);
    },

    formatTime: function (raw) {
        if (!raw) { return ""; }
        var d = new Date(raw);
        if (isNaN(d.getTime())) { return raw; }
        return d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
    }

})