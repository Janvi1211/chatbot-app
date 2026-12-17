({
   doInit: function (component, event, helper) {
    component.set("v.timeValue", new Date().toISOString());
    helper.startTimer(component);
},

    onDestroy: function (component, event, helper) {
        helper.clearTimer(component);
    },

    handleClick: function (component, event, helper) {
        var evt = $A.get("e.c:ChatNotificationEvt");
        if (evt) {
            evt.setParams({
                action: component.get("v.action"),
                targetId: component.get("v.targetId"),
                notificationId: component.get("v.notificationId")
            });
            evt.fire();
        }
        helper.dismiss(component);
    },

    handleClose: function (component, event, helper) {
        event.stopPropagation();
        helper.dismiss(component);
    },

    pause: function (component, event, helper) {
        component._hovered = true;
        helper.clearTimer(component);
    },

    resume: function (component, event, helper) {
        component._hovered = false;
        if (!component.get("v.isLeaving")) {
            helper.startTimer(component);
        }
    },

    // Called by the host when another message arrives from the same sender
    refresh: function (component, event, helper) {
        if (component.get("v.isLeaving")) { return; }
        var args = event.getParam("arguments") || {};
        if (args.title) { component.set("v.title", args.title); }
        component.set("v.message", args.message || "");
        component.set("v.timeValue", new Date().toISOString());
        component.set("v.count", (component.get("v.count") || 1) + 1);
        helper.startTimer(component);
    },

    dismissMethod: function (component, event, helper) {
        helper.dismiss(component);
    },

    handleReplyInput: function (component, event, helper) {
        component.set("v.replyText", event.target.value);
    },

    stopToastClick: function (component, event, helper) {
        event.stopPropagation();
    },

    handleReplyKeydown: function (component, event, helper) {

        if (event.key === "Enter") {
            event.preventDefault();
            event.stopPropagation();

            helper.sendReply(component);
        }
    },

    handleReply: function (component, event, helper) {
        event.stopPropagation();
        helper.sendReply(component);
    }

})