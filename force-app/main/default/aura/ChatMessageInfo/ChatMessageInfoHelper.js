({
    load: function (c, silent) {
        var self = this;
        if (!c.get("v.messageId")) { return; }
        if (!silent) {
            c.set("v.loading", true);
            c.set("v.sections", []);
        }
        c.set("v.error", "");

        var a = c.get("c.getMessageInfo");
        a.setParams({ messageId: c.get("v.messageId"), userId: c.get("v.userId") });
        a.setCallback(this, function (r) {
            if (!c.isValid()) { return; }
            c.set("v.loading", false);

            if (r.getState() !== "SUCCESS") {
                c.set("v.error", self.errorText(r.getError()));
                return;
            }

            var d = r.getReturnValue() || {};
            var text = (d.text || "").replace(/[\u2063\u2064]/g, "");
            c.set("v.preview", text || (d.attachmentName ? "📎 " + d.attachmentName : "Attachment"));
            c.set("v.sentLabel", self.fmt(d.sentTime));

            var group = d.isGroup === true;
            var map = function (list) {
                return (list || []).map(function (m) {
                    return { name: m.name, initials: self.initials(m.name), timeLabel: self.fmt(m.time) };
                });
            };

            c.set("v.sections", [
                { key: "read", title: group ? "Read by" : "Read", dotClass: "miDotRead", rows: map(d.readBy) },
                { key: "delivered", title: group ? "Delivered to" : "Delivered", dotClass: "miDotDelivered", rows: map(d.deliveredTo) },
                { key: "pending", title: group ? "Sent to (not delivered yet)" : "Sent", dotClass: "miDotSent", rows: map(d.pending) }
            ].filter(function (s) { return s.rows.length > 0; }));
        });
        $A.enqueueAction(a);
    },

    initials: function (name) {
        var parts = (name || "").trim().split(" ");
        var out = "";
        for (var i = 0; i < parts.length && i < 2; i++) { out += parts[i].charAt(0).toUpperCase(); }
        return out;
    },

    fmt: function (ms) {
        if (!ms) { return ""; }
        var d = new Date(Number(ms));
        if (isNaN(d.getTime())) { return ""; }
        var now = new Date();
        var t = d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });
        if (d.toDateString() === now.toDateString()) { return "Today, " + t; }
        var y = new Date(now.getTime() - 86400000);
        if (d.toDateString() === y.toDateString()) { return "Yesterday, " + t; }
        return d.toLocaleDateString("en-US", { day: "2-digit", month: "short", year: "numeric" }) + ", " + t;
    },

    errorText: function (err) {
        var code = (err && err[0] && err[0].message) || "";
        var map = {
            NOT_ALLOWED: "Info is available only for your own messages.",
            NOT_FOUND: "Message not found.",
            NOT_AVAILABLE: "Info is not available for this message.",
            NOT_A_MEMBER: "You are no longer a member of this group."
        };
        return map[code] || "Something went wrong. Please try again.";
    }
})