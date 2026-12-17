({
    afterRender: function (component, helper) {
        this.superAfterRender();
        helper.attachKeyListener(component);
    },

    unrender: function (component, helper) {
        helper.detachKeyListener(component);
        this.superUnrender();
    }
})