({
    buildCandidates: function (c) {
        var me = c.get("v.loggedInUserId");
        var list = (c.get("v.users") || [])
            .filter(function (u) { return !u.isGroup && u.Id !== me; })
            .map(function (u) {
                return { Id: u.Id, Full_Name__c: u.Full_Name__c, Initials: u.Initials || "", selected: false };
            });
        c._query = "";
        c.set("v.candidates", list);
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

    create: function (c) {
        var self = this;

        var name = (c.get("v.groupName") || "").trim();

        var selectedUsers = (c.get("v.candidates") || [])
            .filter(function (u) {
                return u.selected;
            });

        var ids = selectedUsers.map(function (u) {
            return u.Id;
        });

        if (!ids.length) {
            c.set("v.error", "Select at least one member.");
            return;
        }

        c.set("v.error", "");
        c.set("v.isSaving", true);

        var a = c.get("c.createGroup");

        a.setParams({
            creatorId: c.get("v.loggedInUserId"),
            groupName: name || null,
            memberIds: ids
        });

        a.setCallback(this, function (r) {
            if (!c.isValid()) {
                return;
            }

            c.set("v.isSaving", false);

            if (r.getState() === "SUCCESS") {
                self.fire(c, "CREATED", r.getReturnValue());
            } else {
                c.set("v.error", self.errorText(r.getError()));
            }
        });

        $A.enqueueAction(a);
    },

    getGroupDisplayName: function (group) {
        if (group.Group_Name__c) {
            return group.Group_Name__c;
        }

        return group.MemberNames || "New Group";
    },

    errorText: function (err) {
        var code = (err && err[0] && err[0].message) || "";
        var map = {
            INVALID_NAME: "Enter a group name (max 80 characters).",
            NO_MEMBERS: "Select at least one member.",
            TOO_MANY_MEMBERS: "Group member limit reached.",
            INVALID_USERS: "One of the selected users no longer exists."
        };
        return map[code] || "Something went wrong. Please try again.";
    },

    fire: function (c, action, groupId) {
        var ev = c.getEvent("groupEvt");
        ev.setParams({ action: action, groupId: groupId || null });
        ev.fire();
    }
})