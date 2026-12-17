({
    // 8 pairs = 16 cards for a 4x4 grid. Emojis vaparya chhe - no image dependency, no copyright issue.
    SYMBOLS : ['🍎','🍌','🍇','🍓','🍒','🍉','🍊','🍋','🥝','🍍','🍑','🥭'],

    initGame : function(component) {
        var totalPairs = component.get("v.totalPairs"); // default 8
        var symbolPool = this.SYMBOLS.slice(0, totalPairs);

        // Duplicate each symbol to make pairs
        var deck = [];
        symbolPool.forEach(function(sym) {
            deck.push({ symbol: sym, isFlipped: false, isMatched: false });
            deck.push({ symbol: sym, isFlipped: false, isMatched: false });
        });

        deck = this.shuffleDeck(deck);

        component.set("v.cards", deck);
        component.set("v.flippedIndexes", []);
        component.set("v.isBoardLocked", false);
        component.set("v.moves", 0);
        component.set("v.matchedPairs", 0);
        component.set("v.player1Score", 0);
        component.set("v.player2Score", 0);
        component.set("v.currentPlayer", 1);
        component.set("v.isGameOver", false);
    },

    shuffleDeck : function(deck) {
        // Fisher-Yates shuffle
        for (var i = deck.length - 1; i > 0; i--) {
            var j = Math.floor(Math.random() * (i + 1));
            var temp = deck[i];
            deck[i] = deck[j];
            deck[j] = temp;
        }
        return deck;
    },

    flipCard : function(component, idx) {
        var cards = component.get("v.cards");
        var flippedIndexes = component.get("v.flippedIndexes");

        var card = cards[idx];

        // Ignore if already flipped/matched or 2 cards already open
        if (!card || card.isFlipped || card.isMatched || flippedIndexes.length >= 2) {
            return;
        }

        card.isFlipped = true;
        cards[idx] = card;
        flippedIndexes.push(idx);

        component.set("v.cards", cards);
        component.set("v.flippedIndexes", flippedIndexes);

        if (flippedIndexes.length === 2) {
            component.set("v.isBoardLocked", true);
            this.evaluateMatch(component);
        }
    },

    evaluateMatch : function(component) {
        var helper = this;
        var cards = component.get("v.cards");
        var flippedIndexes = component.get("v.flippedIndexes");

        var firstIdx = flippedIndexes[0];
        var secondIdx = flippedIndexes[1];

        var isMatch = cards[firstIdx].symbol === cards[secondIdx].symbol;

        var moves = component.get("v.moves");
        component.set("v.moves", moves + 1);

        // Short delay so user can see both flipped cards before we resolve
        setTimeout($A.getCallback(function() {
            var cardsNow = component.get("v.cards");

            if (isMatch) {
                cardsNow[firstIdx].isMatched = true;
                cardsNow[secondIdx].isMatched = true;

                var matchedPairs = component.get("v.matchedPairs") + 1;
                component.set("v.matchedPairs", matchedPairs);

                // Score point for double player mode
                if (component.get("v.gameMode") === "double") {
                    var currentPlayer = component.get("v.currentPlayer");
                    if (currentPlayer === 1) {
                        component.set("v.player1Score", component.get("v.player1Score") + 1);
                    } else {
                        component.set("v.player2Score", component.get("v.player2Score") + 1);
                    }
                    // Matching pair = same player plays again (standard memory game rule)
                }
            } else {
                cardsNow[firstIdx].isFlipped = false;
                cardsNow[secondIdx].isFlipped = false;

                // No match in double player mode -> turn switches
                if (component.get("v.gameMode") === "double") {
                    var current = component.get("v.currentPlayer");
                    component.set("v.currentPlayer", current === 1 ? 2 : 1);
                }
            }

            component.set("v.cards", cardsNow);
            component.set("v.flippedIndexes", []);
            component.set("v.isBoardLocked", false);

            helper.checkGameOver(component);
        }), 800);
    },

    checkGameOver : function(component) {
        var matchedPairs = component.get("v.matchedPairs");
        var totalPairs = component.get("v.totalPairs");

        if (matchedPairs === totalPairs) {
            var msg = "";
            if (component.get("v.gameMode") === "single") {
                msg = "Tame " + component.get("v.moves") + " moves ma game complete karyu! 🎉";
            } else {
                var p1 = component.get("v.player1Score");
                var p2 = component.get("v.player2Score");
                if (p1 > p2) {
                    msg = "🔵 Player 1 wins! (" + p1 + " - " + p2 + ")";
                } else if (p2 > p1) {
                    msg = "🔴 Player 2 wins! (" + p2 + " - " + p1 + ")";
                } else {
                    msg = "It's a tie! (" + p1 + " - " + p2 + ")";
                }
            }
            component.set("v.resultMessage", msg);
            component.set("v.isGameOver", true);
        }
    }
})