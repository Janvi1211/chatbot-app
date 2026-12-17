({
    doInit: function (cmp, event, helper) {
        helper.newGame(cmp, cmp.get("v.difficulty"));
    },

    handleCellClick: function (cmp, event, helper) {
        var idx = parseInt(event.currentTarget.dataset.index, 10);
        helper.selectCell(cmp, idx);
    },

    handleNumberClick: function (cmp, event, helper) {
        var num = parseInt(event.currentTarget.dataset.num, 10);
        helper.setValue(cmp, num);
    },

    handleEraseClick: function (cmp, event, helper) {
        helper.setValue(cmp, 0);
    },

    handleDifficultyClick: function (cmp, event, helper) {
        var diff = event.currentTarget.dataset.diff;
        cmp.set("v.difficulty", diff);
        helper.newGame(cmp, diff);
    },

    handleToggleNotes: function (cmp, event, helper) {
        cmp.set("v.notesMode", !cmp.get("v.notesMode"));
    },

    handleUndo: function (cmp, event, helper) {
        helper.undo(cmp);
    },

    handleHint: function (cmp, event, helper) {
        helper.giveHint(cmp);
    },

    handleNewGame: function (cmp, event, helper) {
        cmp.set("v.showOverlay", false);
        helper.newGame(cmp, cmp.get("v.difficulty"));
    }
})