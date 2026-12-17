({
    doInit: function (c, e, h) { h.load(c, false); },
    messageChanged: function (c, e, h) { h.load(c, false); },   // another message's Info clicked
    reload: function (c, e, h) { h.load(c, true); },            // live refresh, no "Loading..." flicker
    close: function (c) { c.set("v.visible", false); }
})