({
    doInit: function (component, event, helper) {
        helper.armBrowserPermission(component);
    },

    onDestroy: function (component, event, helper) {
        helper.cleanup(component);
    },

    show: function (component, event, helper) {
        var args = event.getParam("arguments") || {};
        helper.show(component, args.config || {});
    },

    dismissByKey: function (component, event, helper) {
        var args = event.getParam("arguments") || {};
        helper.dismissByKey(component, args.key);
    },

    clearAll: function (component, event, helper) {
        helper.clearAll(component);
    }
})