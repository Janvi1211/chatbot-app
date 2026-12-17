({
    doInit: function (component, event, helper) {
        var savedTheme = localStorage.getItem("chatbotTheme");
        component.set("v.themeClass", savedTheme !== "dark");
        helper.checkLogin(component);
    },

    login: function (component, event, helper) {
        helper.login(component);
    },

    register: function (component, event, helper) {
        component.set("v.showRegister", true);
    },

    validatePhone: function (component, event, helper) {
        var value = component.get("v.regPhone");
        if (value) {
            value = value.replace(/\D/g, ""); // Remove non-digits
            value = value.substring(0, 10);   // Max 10 digits
            component.set("v.regPhone", value);
        }
    },

    backToLogin: function (component, event, helper) {
        component.set("v.showRegister", false);
    },

    saveUser: function (component, event, helper) {
        helper.saveUser(component);
    },

    toggleLoginPassword: function (component) {
        var type = component.get("v.loginPasswordType");
        component.set("v.loginPasswordType", type === "password" ? "text" : "password");
        component.set("v.loginEyeIcon", type === "password" ? "utility:hide" : "utility:preview");
    },

    toggleRegisterPassword: function (component) {
        var type = component.get("v.registerPasswordType");
        component.set("v.registerPasswordType", type === "password" ? "text" : "password");
        component.set("v.registerEyeIcon", type === "password" ? "utility:hide" : "utility:preview");
    },

    toggleConfirmPassword: function (component) {
        var type = component.get("v.confirmPasswordType");
        component.set("v.confirmPasswordType", type === "password" ? "text" : "password");
        component.set("v.confirmEyeIcon", type === "password" ? "utility:hide" : "utility:preview");
    },

})