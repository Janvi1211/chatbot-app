({
    call: function (c, method, params, onOk) {
        var self = this;
        c.set("v.busy", true);
        c.set("v.error", "");
        var a = c.get("c." + method);
        a.setParams(params);
        a.setCallback(this, function (r) {
            if (!c.isValid()) { return; }
            c.set("v.busy", false);
            if (r.getState() === "SUCCESS") { onOk(r.getReturnValue()); }
            else { c.set("v.error", self.errorText(r.getError())); }
        });
        $A.enqueueAction(a);
    },

    load: function (c) {
        var self = this;
        this.call(c, "getGroupDetails",
            { groupId: c.get("v.groupId"), userId: c.get("v.loggedInUserId") },
            function (d) {
                c.set("v.groupName", d.name || "");
                c.set("v.editName", d.name || "");
                c.set("v.displayName", d.displayName || d.name || "");
                c.set("v.isAdmin", d.isAdmin);
                c.set("v.members", (d.members || []).map(function (m) {
                    m.initials = self.initials(m.name);
                    m.toggleValue = (m.isAdmin ? "demote|" : "promote|") + m.userId;
                    m.toggleLabel = m.isAdmin ? "Remove admin" : "Make admin";
                    m.removeValue = "remove|" + m.userId;
                    return m;
                }));
            });
    },

    initials: function (name) {
        var parts = (name || "").trim().split(" ");
        var out = "";
        for (var i = 0; i < parts.length && i < 2; i++) { out += parts[i].charAt(0).toUpperCase(); }
        return out;
    },

    buildCandidates: function (c) {
        var self = this;
        var inGroup = {};
        (c.get("v.members") || []).forEach(function (m) { inGroup[m.userId] = true; });
        c.set("v.candidates", (c.get("v.users") || [])
            .filter(function (u) { return !u.isGroup && !inGroup[u.Id]; })
            .map(function (u) {
                return { Id: u.Id, Full_Name__c: u.Full_Name__c, Initials: u.Initials || self.initials(u.Full_Name__c), selected: false };
            }));
        c._query = "";
        this.refresh(c);
    },

    refresh: function (c) {
        var q = (c._query || "").trim().toLowerCase();
        var all = c.get("v.candidates") || [];
        c.set("v.visible", q ? all.filter(function (u) {
            return (u.Full_Name__c || "").toLowerCase().indexOf(q) !== -1;
        }) : all);
        c.set("v.selectedCount", all.filter(function (u) { return u.selected; }).length);
    },

    toggle: function (c, id) {
        c.set("v.candidates", (c.get("v.candidates") || []).map(function (u) {
            return u.Id === id ? Object.assign({}, u, { selected: !u.selected }) : u;
        }));
        this.refresh(c);
    },

    errorText: function (err) {
        var code = (err && err[0] && err[0].message) || "";
        var map = {
            CREATOR_PROTECTED: "The group creator can't be removed or demoted.",
            INVALID_NAME: "Enter a group name (max 80 characters).",
            NO_MEMBERS: "Select at least one member.",
            TOO_MANY_MEMBERS: "Group member limit reached.",
            NOT_ADMIN: "Only group admins can do this.",
            LAST_ADMIN: "A group needs at least one admin.",
            NOT_A_MEMBER: "You are no longer a member of this group."
        };
        return map[code] || "Something went wrong. Please try again.";
    },

    fire: function (c, action, groupId) {
        var ev = c.getEvent("groupEvt");
        ev.setParams({ action: action, groupId: groupId || null });
        ev.fire();
    }
})