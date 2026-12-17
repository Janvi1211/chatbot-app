({
    initRecentEmojis: function (component) {
        var recent = component.get("v.recentEmojis");
        if (recent && recent.length) { return; }
        try {
            var stored = sessionStorage.getItem(component.get("v.storageKey"));
            if (stored) {
                var parsed = JSON.parse(stored);
                if (Array.isArray(parsed)) { component.set("v.recentEmojis", parsed); }
            }
        } catch (e) { /* ignore */ }
    },

    attachOutsideClickListener: function (component) {
        var self = this;
        this.removeOutsideClickListener(component);

        var handler = function (evt) {
            if (!component.isValid()) { return; }
            var picker = component.find("emojiPicker");
            var pickerEl = picker ? picker.getElement() : null;
            if (pickerEl && !pickerEl.contains(evt.target) && !evt.target.classList.contains("emojiBtn")) {
                $A.getCallback(function () {
                    if (component.isValid()) {
                        component.set("v.isOpen", false);
                    }
                })();
            }
        };
        component._emojiOutsideClickHandler = handler;
        window.setTimeout(function () {
            if (component._emojiOutsideClickHandler === handler) {
                document.addEventListener("click", handler);
            }
        }, 0);
    },

    removeOutsideClickListener: function (component) {
        if (component._emojiOutsideClickHandler) {
            document.removeEventListener("click", component._emojiOutsideClickHandler);
            component._emojiOutsideClickHandler = null;
        }
    },

    switchCategory: function (component, event) {
        var cat = event.currentTarget.dataset.cat;
        component.set("v.activeCategory", cat);
        component.set("v.emojiSearchTerm", "");
        this.loadCategoryEmojis(component, cat);
    },

    loadCategoryEmojis: function (component, cat) {
        var self = this;
        if (cat === "recent") {
            var recent = component.get("v.recentEmojis") || [];
            component.set("v.currentEmojis", self.filterSupportedEmojis(
                recent.map(function (e) { return { e: e, n: 'recent' }; })
            ));
            return;
        }
        var data = component.get("v.emojiData") || {};
        component.set("v.currentEmojis", self.filterSupportedEmojis(data[cat] || []));
    },

    searchEmoji: function (component, event) {
        var term = "";

        // Get the latest value from the search box
        if (event && event.getSource) {
            term = event.getSource().get("v.value") || "";
        } else {
            term = component.get("v.emojiSearchTerm") || "";
        }

        term = term.trim().toLowerCase();
        component.set("v.emojiSearchTerm", term);

        var data = component.get("v.emojiData") || {};

        // Restore the active category when the search is cleared
        if (!term) {
            this.loadCategoryEmojis(component, component.get("v.activeCategory"));
            return;
        }

        // Common search synonyms (WhatsApp-style search improvement)
        var synonyms = {
            happy: "smile smiling grin joy laugh face",
            smile: "happy smiling grin joy",
            laughing: "laugh funny joy haha",
            laugh: "laughing funny joy haha",
            funny: "laugh laughing haha joy",
            sad: "cry crying tear frown unhappy",
            crying: "cry sad tears sob",
            love: "heart affection romance kiss",
            heart: "love affection romance",
            angry: "anger mad rage furious",
            mad: "angry rage furious",
            cool: "sunglasses confident",
            fire: "flame hot burning",
            hot: "fire flame burning",
            food: "eat meal restaurant cooking",
            eat: "food meal hungry",
            drink: "beverage coffee tea water",
            animal: "animals pet wildlife",
            dog: "puppy animal pet",
            cat: "kitten animal pet",
            flower: "blossom rose plant",
            nature: "plant flower tree leaf",
            hand: "finger palm gesture",
            hello: "wave greeting hi",
            hi: "hello wave greeting",
            bye: "goodbye wave farewell",
            goodbye: "bye wave farewell",
            thanks: "thank grateful gratitude",
            thank: "thanks grateful gratitude",
            yes: "approve agree thumb check",
            no: "disagree cross deny",
            sleep: "tired night zzz dream",
            birthday: "cake party celebration",
            party: "celebration birthday confetti",
            money: "cash coin dollar rich",
            travel: "trip airplane vacation journey",
            car: "vehicle automobile driving",
            music: "song note musical",
            sport: "game football soccer basketball",
            sick: "ill illness mask fever",
            scared: "fear frightened scream",
            kiss: "kissing affection love",
            thinking: "think ponder curious",
            warning: "alert danger caution",
            celebration: "party confetti festive"
        };

        // Expand the search term
        var searchTerms = [term];

        if (synonyms[term]) {
            searchTerms = searchTerms.concat(synonyms[term].split(" "));
        }

        // Also match partial synonym keys
        Object.keys(synonyms).forEach(function (key) {
            if (key.indexOf(term) !== -1 || term.indexOf(key) !== -1) {
                searchTerms.push(key);
                searchTerms = searchTerms.concat(synonyms[key].split(" "));
            }
        });

        // Remove duplicate search words
        searchTerms = searchTerms.filter(function (word, index, arr) {
            return word && arr.indexOf(word) === index;
        });

        // Collect all emojis from all categories
        var allEmojis = [];

        Object.keys(data).forEach(function (category) {
            if (Array.isArray(data[category])) {
                allEmojis = allEmojis.concat(data[category]);
            }
        });

        // Remove duplicate emoji characters
        var seen = {};

        allEmojis = allEmojis.filter(function (item) {
            if (!item || !item.e || seen[item.e]) {
                return false;
            }

            seen[item.e] = true;
            return true;
        });

        // Convert all searchable text in an emoji object to one string
        function getSearchText(item) {
            var text = "";

            Object.keys(item || {}).forEach(function (key) {
                if (key === "e") {
                    return;
                }

                var value = item[key];

                if (typeof value === "string") {
                    text += " " + value;
                } else if (Array.isArray(value)) {
                    text += " " + value.join(" ");
                }
            });

            return text.toLowerCase();
        }

        // Match names, tags, aliases, keywords and other textual data
        var filtered = allEmojis.filter(function (item) {
            var searchableText = getSearchText(item);

            return searchTerms.some(function (word) {
                return searchableText.indexOf(word) !== -1;
            });
        });

        // Filter unsupported emojis using your existing function
        component.set(
            "v.currentEmojis",
            this.filterSupportedEmojis(filtered)
        );
    },

    selectEmoji: function (component, event) {
        var emoji = event.currentTarget.dataset.emoji;
        if (!emoji) { return; }

        // recent emojis
        var max = component.get("v.maxRecent") || 24;
        var recent = component.get("v.recentEmojis") || [];
        recent = recent.filter(function (e) { return e !== emoji; });
        recent.unshift(emoji);
        if (recent.length > max) {
            recent = recent.slice(0, max);
        }
        component.set("v.recentEmojis", recent);
        try {
            sessionStorage.setItem(component.get("v.storageKey"), JSON.stringify(recent));
        } catch (e) { /* ignore */ }

        // tell the parent
        var evt = component.getEvent("emojiSelected");
        evt.setParams({ emoji: emoji, source: component.get("v.source") });
        evt.fire();
    },

    isEmojiSupported: function (emoji) {
        try {
            var cache = this._emojiSupport || (this._emojiSupport = {});
            if (cache.hasOwnProperty(emoji)) { return cache[emoji]; }

            var canvas = this._emojiCanvas || (this._emojiCanvas = document.createElement("canvas"));
            canvas.width = 40;
            canvas.height = 40;
            var ctx = canvas.getContext("2d");
            ctx.textBaseline = "top";
            ctx.font = "24px sans-serif";

            // 1. A combined emoji that is not supported is drawn as several glyphs, so it is much wider
            var single = ctx.measureText("\uD83D\uDE00").width;
            var width = ctx.measureText(emoji).width;
            var ok = width <= single * 1.7;

            // 2. A missing emoji is drawn as a plain black placeholder, a real one has colour
            if (ok && emoji.charCodeAt(0) >= 0xD800 && emoji.charCodeAt(0) <= 0xDBFF) {
                ctx.clearRect(0, 0, 40, 40);
                ctx.fillStyle = "#000";
                ctx.fillText(emoji, 4, 4);
                var px = ctx.getImageData(0, 0, 40, 40).data;
                var hasColour = false;
                for (var i = 0; i < px.length; i += 4) {
                    if (px[i + 3] > 0 && (px[i] > 8 || px[i + 1] > 8 || px[i + 2] > 8)) {
                        hasColour = true;
                        break;
                    }
                }
                ok = hasColour;
            }

            cache[emoji] = ok;
            return ok;
        } catch (e) {
            return true;   // if the check fails, show the emoji
        }
    },

    filterSupportedEmojis: function (list) {
        var self = this;
        return (list || []).filter(function (item) {
            return self.isEmojiSupported(item.e);
        });
    },

    // Teams-style: open below the hover pill, flip above if no room, stay inside the screen
    positionPicker: function (component) {
        if (!component.get("v.popupMode")) { return; }
        var anchor = component.get("v.anchorRect");

        window.setTimeout($A.getCallback(function () {
            if (!component.isValid() || !component.get("v.isOpen")) { return; }
            var picker = component.find("emojiPicker");
            var el = picker ? picker.getElement() : null;
            if (!el) { return; }

            var w = el.offsetWidth, h = el.offsetHeight;
            var vw = window.innerWidth, vh = window.innerHeight, gap = 8;
            var top, left;

            if (anchor) {
                // vertical: below the pill, otherwise above it
                top = anchor.bottom + gap;
                if (top + h > vh - gap) { top = anchor.top - h - gap; }

                // horizontal: align to pill's left, otherwise to its right edge
                left = anchor.left;
                if (left + w > vw - gap) { left = anchor.right - w; }
            } else {
                top = (vh - h) / 2;
                left = (vw - w) / 2;
            }

            top = Math.max(gap, Math.min(top, vh - h - gap));
            left = Math.max(gap, Math.min(left, vw - w - gap));

            el.style.top = top + "px";
            el.style.left = left + "px";
            el.style.visibility = "visible";
        }), 10);
    },
})