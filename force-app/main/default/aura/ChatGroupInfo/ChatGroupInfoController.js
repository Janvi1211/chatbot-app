({
    doInit: function (c, e, h) { h.load(c); },
    stop: function (c, e) { e.stopPropagation(); },
    close: function (c, e, h) { h.fire(c, "CLOSE_INFO"); },
    nameInput: function (c, e) { c.set("v.editName", e.target.value); },

    saveName: function (c, e, h) {
        var newName = (c.get("v.editName") || "").trim();
        // Group name is required when renaming
        if (!newName) {
            c.set("v.error", "Please enter a group name.");
            return;
        }
        if (newName.length > 80) {
            c.set("v.error", "Group name cannot exceed 80 characters.");
            return;
        }

        c.set("v.error", "");
        h.call(c, "renameGroup", {
            groupId: c.get("v.groupId"),
            actorId: c.get("v.loggedInUserId"),
            newName: newName
        }, function () {

            // Update the actual saved group name
            c.set("v.editName", newName);

            // Close the edit mode
            c.set("v.mode", "view");

            // Refresh group list
            h.fire(c, "REFRESH");

            // Reload group details
            h.load(c);
        });
    },

    startAdd: function (c, e, h) { h.buildCandidates(c); c.set("v.mode", "add"); },
    cancelAdd: function (c) { c.set("v.mode", "view"); c.set("v.error", ""); },
    search: function (c, e, h) { c._query = e.target.value || ""; h.refresh(c); },
    toggle: function (c, e, h) { h.toggle(c, e.currentTarget.dataset.id); },

    confirmAdd: function (c, e, h) {
        var ids = (c.get("v.candidates") || []).filter(function (u) { return u.selected; })
            .map(function (u) { return u.Id; });
        h.call(c, "addMembers", {
            groupId: c.get("v.groupId"), actorId: c.get("v.loggedInUserId"), userIds: ids
        }, function () { c.set("v.mode", "view"); h.fire(c, "REFRESH"); h.load(c); });
    },

    memberAction: function (c, e, h) {
        var uid = e.currentTarget.dataset.uid;
        var act = e.currentTarget.dataset.action;
        var gid = c.get("v.groupId"), me = c.get("v.loggedInUserId");
        var done = function () { h.fire(c, "REFRESH"); h.load(c); };
        if (act === "remove") {
            if (!window.confirm("Remove this member from the group?")) { return; }
            h.call(c, "removeMember", { groupId: gid, actorId: me, targetId: uid }, done);
        } else {
            h.call(c, "setAdmin", { groupId: gid, actorId: me, targetId: uid, makeAdmin: act === "promote" }, done);
        }
    },

    leave: function (c, e, h) {
        if (!window.confirm("Exit this group?")) { return; }
        h.call(c, "leaveGroup", { groupId: c.get("v.groupId"), userId: c.get("v.loggedInUserId") },
            function () { h.fire(c, "LEFT"); });
    }
})