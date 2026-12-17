({
    doInit: function (component, event, helper) {
        if (component.get("v.autoFocus")) {
            helper.focusInput(component, 80);
        }
        if ((component.get("v.query") || "").trim()) {
            helper.runSearch(component, false);
        }
    },

    onInput: function (component, event, helper) {
        var value = event.target.value || "";
        component.set("v.query", value);

        if (component.get("v.searchOnEnter")) {
            // Enter mode: fakt khali box thay to turant clear thay
            if (!value.trim()) {
                helper.runSearch(component, false);
            }
            return;
        }
        helper.scheduleSearch(component);
    },

    onKeydown: function (component, event, helper) {
        var key = event.key;

        if (key === "Escape") {
            event.preventDefault();
            event.stopPropagation();
            if (component.get("v.showClose")) {
                helper.close(component);
            } else if ((component.get("v.query") || "").length) {
                component.set("v.query", "");
                helper.runSearch(component, false);
            }
            return;
        }

        if (key === "Enter") {
            event.preventDefault();
            event.stopPropagation();

            // Enter mode: Enter = search
            if (component.get("v.searchOnEnter")) {
                component.set("v.query", event.target.value || "");
                helper.runSearch(component, false);
                return;
            }

            // search still pending (debounce) -> run it now instead of navigating
            if (component._timer) {
                window.clearTimeout(component._timer);
                component._timer = null;
                component.set("v.query", event.target.value || "");
                helper.runSearch(component, false);
                return;
            }
            helper.navigate(component, event.shiftKey ? 1 : -1);
        }
    },

    onItemsChange: function (component, event, helper) {
        if (component._committed || (component.get("v.query") || "").trim()) {
            helper.runSearch(component, true);
        }
    },

    onClear: function (component, event, helper) {
        if (component._timer) {
            window.clearTimeout(component._timer);
            component._timer = null;
        }
        component.set("v.query", "");
        helper.runSearch(component, false);
        helper.focusInput(component, 0);
    },

    onPrev: function (component, event, helper) {
        helper.navigate(component, -1);
    },

    onNext: function (component, event, helper) {
        helper.navigate(component, 1);
    },

    onClose: function (component, event, helper) {
        helper.close(component);
    },

    focusInputMethod: function (component, event, helper) {
        helper.focusInput(component, 0);
    },

    resetMethod: function (component, event, helper) {
        if (component._timer) {
            window.clearTimeout(component._timer);
            component._timer = null;
        }
        component.set("v.query", "");
        helper.runSearch(component, false);
    }
})