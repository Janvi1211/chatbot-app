({
    doInit: function (c, e, h) { h.buildCandidates(c); },
    stop: function (c, e) { e.stopPropagation(); },
    nameInput: function (c, e) { c.set("v.groupName", e.target.value); },
    search: function (c, e, h) { c._query = e.target.value || ""; h.refresh(c); },
    toggle: function (c, e, h) { h.toggle(c, e.currentTarget.dataset.id); },
    close: function (c, e, h) { h.fire(c, "CLOSE_CREATE"); },
    create: function (c, e, h) { h.create(c); }
})