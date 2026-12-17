({
    toggleEmojiPicker: function (component, event, helper) {
        component.set("v.isOpen", !component.get("v.isOpen"));
    },

    handleOpenChange: function (component, event, helper) {
        if (component.get("v.isOpen")) {
            helper.initRecentEmojis(component);

            var recent = component.get("v.recentEmojis") || [];
            if (component.get("v.activeCategory") === "recent" && !recent.length) {
                component.set("v.activeCategory", "smileys_emotion");
            }

            if ((component.get("v.emojiSearchTerm") || "").trim()) {
                helper.searchEmoji(component);
            } else {
                helper.loadCategoryEmojis(component, component.get("v.activeCategory"));
            }
            helper.positionPicker(component);
            helper.attachOutsideClickListener(component);
        } else {
            helper.removeOutsideClickListener(component);
        }
    },

    handleAnchorChange: function (component, event, helper) {
        if (component.get("v.isOpen")) {
            helper.positionPicker(component);
        }
    },

    handleDataChange: function (component, event, helper) {
        if (component.get("v.isOpen")) {
            if ((component.get("v.emojiSearchTerm") || "").trim()) {
                helper.searchEmoji(component);
            } else {
                helper.loadCategoryEmojis(component, component.get("v.activeCategory"));
            }
        }
    },

    handleDestroy: function (component, event, helper) {
        helper.removeOutsideClickListener(component);
    },

    switchCategory: function (component, event, helper) {
        helper.switchCategory(component, event);
    },

    searchEmoji: function (component, event, helper) {
        helper.searchEmoji(component, event);
    },

    selectEmoji: function (component, event, helper) {
        helper.selectEmoji(component, event);
    },

    stopEmojiPickerClick: function (component, event, helper) {
        event.stopPropagation();
    }
})