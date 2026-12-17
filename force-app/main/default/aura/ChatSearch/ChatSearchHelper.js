({
    scheduleSearch: function (component) {
        var self = this;
        if (component._timer) {
            window.clearTimeout(component._timer);
        }
        component._timer = window.setTimeout($A.getCallback(function () {
            component._timer = null;
            if (component.isValid()) {
                self.runSearch(component, false);
            }
        }), component.get("v.debounceMs"));
    },

    // isRefresh = true  -> items changed (live data), keep the last submitted search
    // isRefresh = false -> user typed / pressed Enter / cleared
    runSearch: function (component, isRefresh) {
        var typed = (component.get("v.query") || "").trim();

        // Enter mode ma refresh vakhate unsubmitted text vaparvo nahi, last submitted query vapro
        var query = (isRefresh && component.get("v.searchOnEnter")) ? (component._committed || "") : typed;
        component._committed = query;

        var caseSensitive = component.get("v.caseSensitive");
        var searched = query.length >= component.get("v.minChars");
        var prevActiveId = isRefresh ? this.activeId(component) : null;
        var ids = [];

        if (searched) {
            var needle = caseSensitive ? query : query.toLowerCase();
            var items = component.get("v.items") || [];
            var fields = this.fields(component);
            var idField = component.get("v.idField");
            var excludeField = component.get("v.excludeField");

            for (var i = 0; i < items.length; i++) {
                var it = items[i];
                if (!it) { continue; }
                if (excludeField && it[excludeField]) { continue; }
                var id = it[idField];
                if (!id) { continue; }

                for (var f = 0; f < fields.length; f++) {
                    var val = this.read(it, fields[f]);
                    if (val === null || val === undefined || val === "") { continue; }
                    var hay = caseSensitive ? String(val) : String(val).toLowerCase();
                    if (hay.indexOf(needle) !== -1) {
                        ids.push(String(id));
                        break;
                    }
                }
            }
        }

        var idx = -1;
        if (ids.length) {
            var keep = prevActiveId ? ids.indexOf(prevActiveId) : -1;
            if (keep !== -1) {
                idx = keep;
            } else {
                idx = component.get("v.startFrom") === "first" ? 0 : ids.length - 1;
            }
        }

        var sig = query + "|" + ids.join(",") + "|" + idx;

        component.set("v.hasSearched", searched);
        component.set("v.matchIds", ids);
        component.set("v.activeIndex", idx);

        // nothing changed on a refresh -> don't bother the parent
        if (isRefresh && sig === component._lastSig) { return; }
        component._lastSig = sig;

        this.fire(component, isRefresh ? "REFRESH" : "SEARCH");
    },

    navigate: function (component, delta) {
        var ids = component.get("v.matchIds") || [];
        if (!ids.length) { return; }

        var idx = component.get("v.activeIndex");
        idx = (idx + delta + ids.length) % ids.length;
        component.set("v.activeIndex", idx);

        component._lastSig = (component._committed || "") + "|" + ids.join(",") + "|" + idx;
        this.fire(component, "NAVIGATE");
    },

    close: function (component) {
        this.fire(component, "CLOSE");
    },

    fire: function (component, action) {
        var ids = component.get("v.matchIds") || [];
        var idx = component.get("v.activeIndex");

        var evt = component.getEvent("searchEvent");
        evt.setParams({
            action: action,
            query: component._committed || "",
            caseSensitive: component.get("v.caseSensitive"),
            matchIds: ids,
            activeId: (idx >= 0 && idx < ids.length) ? ids[idx] : null,
            activeIndex: idx,
            total: ids.length
        });
        evt.fire();
    },

    activeId: function (component) {
        var ids = component.get("v.matchIds") || [];
        var idx = component.get("v.activeIndex");
        return (idx >= 0 && idx < ids.length) ? ids[idx] : null;
    },

    fields: function (component) {
        var f = component.get("v.searchFields") || [];
        if (typeof f === "string") { f = f.split(","); }
        return f.map(function (s) { return String(s).trim(); }).filter(Boolean);
    },

    // supports nested paths too, e.g. "Account.Name"
    read: function (obj, path) {
        var parts = path.split(".");
        var v = obj;
        for (var i = 0; i < parts.length; i++) {
            if (v === null || v === undefined) { return null; }
            v = v[parts[i]];
        }
        return v;
    },

    focusInput: function (component, delay) {
        window.setTimeout($A.getCallback(function () {
            if (!component.isValid()) { return; }
            var cmp = component.find("searchInput");
            var el = cmp && cmp.getElement ? cmp.getElement() : null;
            if (el) {
                el.focus();
                el.select();
            }
        }), delay || 0);
    }
})