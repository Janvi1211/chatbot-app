({
    doInit : function(component, event, helper) {
        // Nothing to load from server, purely client-side game
    },

    selectSinglePlayer : function(component, event, helper) {
        component.set("v.gameMode", "single");
    },

    selectDoublePlayer : function(component, event, helper) {
        component.set("v.gameMode", "double");
    },

    startGame : function(component, event, helper) {
        helper.initGame(component);
        component.set("v.gameStarted", true);
    },

    resetGame : function(component, event, helper) {
        component.set("v.isGameOver", false);
        component.set("v.gameStarted", false);
        component.set("v.moves", 0);
        component.set("v.matchedPairs", 0);
        component.set("v.player1Score", 0);
        component.set("v.player2Score", 0);
        component.set("v.currentPlayer", 1);
        component.set("v.flippedIndexes", []);
        component.set("v.cards", []);
    },

    handleCardClick : function(component, event, helper) {
        if (component.get("v.isBoardLocked")) {
            return;
        }

        var idx = parseInt(event.currentTarget.dataset.index, 10);
        helper.flipCard(component, idx);
    }
})