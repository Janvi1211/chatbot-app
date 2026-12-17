({
    show: function (component, cfg) {
        var self = this;
        var registry = component._registry || (component._registry = {});
        var key = String(cfg.groupKey || ("N" + Date.now()));

        if (cfg.sound !== false) {
            this.playSound(component);
        }
        this.showBrowserNotification(component, cfg, key);

        // Same sender already has a toast on screen -> update it (count badge)
        var existing = registry[key];
        if (existing && existing.isValid() && !existing.get("v.isLeaving")) {
            existing.refresh(cfg.title, cfg.message, cfg.timeLabel);
            return;
        }

        var duration = (cfg.duration !== undefined && cfg.duration !== null)
            ? cfg.duration
            : component.get("v.duration");

        $A.createComponent(
            "c:ChatNotificationToast",
            {
                "notificationId": key,
                "action": cfg.action || "OPEN_CHAT",
                "targetId": cfg.targetId || "",
                "isGroup": cfg.isGroup === true,
                "groupId": cfg.groupId || (cfg.isGroup ? cfg.targetId : "") || "",
                "title": cfg.title || "",
                "message": cfg.message || "",
                "initials": cfg.initials || "",
                "timeLabel": cfg.timeLabel || "",
                "duration": duration,
                "theme": component.get("v.theme")
            },
            function (toast, status, errorMessage) {
                if (!component.isValid()) { return; }

                if (status !== "SUCCESS") {
                    console.error("ChatNotificationToast create failed:", status, errorMessage);
                    return;
                }

                registry[key] = toast;

                var toasts = (component.get("v.toasts") || []).filter(function (t) {
                    return t.isValid();
                });
                toasts.push(toast);

                // Keep only the newest N visible
                var max = component.get("v.maxVisible") || 4;
                for (var i = 0; i < toasts.length - max; i++) {
                    toasts[i].dismiss();
                }

                component.set("v.toasts", toasts);
            }
        );
    },

    dismissByKey: function (component, key) {
        var registry = component._registry || {};
        var toast = registry[String(key)];
        if (toast && toast.isValid()) {
            toast.dismiss();
        }
        delete registry[String(key)];
    },

    clearAll: function (component) {
        (component.get("v.toasts") || []).forEach(function (t) {
            if (t.isValid()) { t.dismiss(); }
        });
        component._registry = {};
    },

    // ---------- Sound (generated with WebAudio, no static resource needed) ----------
    playSound: function (component) {
        if (!component.get("v.soundEnabled")) { return; }
        try {
            var Ctx = window.AudioContext || window.webkitAudioContext;
            if (!Ctx) { return; }

            var ctx = component._audioCtx || (component._audioCtx = new Ctx());
            if (ctx.state === "suspended") { ctx.resume(); }

            var now = ctx.currentTime;
            var osc = ctx.createOscillator();
            var gain = ctx.createGain();

            osc.type = "sine";
            osc.frequency.setValueAtTime(880, now);
            osc.frequency.setValueAtTime(1175, now + 0.09);

            gain.gain.setValueAtTime(0.0001, now);
            gain.gain.exponentialRampToValueAtTime(0.15, now + 0.01);
            gain.gain.exponentialRampToValueAtTime(0.0001, now + 0.25);

            osc.connect(gain);
            gain.connect(ctx.destination);
            osc.start(now);
            osc.stop(now + 0.26);
        } catch (e) {
            // sound is optional - never break the notification
        }
    },

    // ---------- Browser (OS) notification, only when the tab is hidden ----------
    armBrowserPermission: function (component) {
        try {
            if (!component.get("v.browserNotifications")) { return; }
            if (!window.Notification || Notification.permission !== "default") { return; }

            // permission prompt needs a user gesture -> ask on first click
            component._permHandler = function () {
                try { Notification.requestPermission(); } catch (e) { /* ignore */ }
                document.removeEventListener("click", component._permHandler, true);
                component._permHandler = null;
            };
            document.addEventListener("click", component._permHandler, true);
        } catch (e) {
            // ignore
        }
    },

    showBrowserNotification: function (component, cfg, key) {
        try {
            if (!component.get("v.browserNotifications")) { return; }
            if (!document.hidden) { return; }
            if (!window.Notification || Notification.permission !== "granted") { return; }

            var opts = { body: cfg.message || "" };
            if (key) {
                opts.tag = key;
                opts.renotify = true;
            }

            var n = new Notification(cfg.title || "New message", opts);
            n.onclick = $A.getCallback(function () {
                window.focus();
                n.close();
                var evt = $A.get("e.c:ChatNotificationEvt");
                if (evt) {
                    evt.setParams({
                        action: cfg.action || "OPEN_CHAT",
                        targetId: cfg.targetId || "",
                        notificationId: key
                    });
                    evt.fire();
                }
            });
        } catch (e) {
            // OS notifications are optional
        }
    },

    cleanup: function (component) {
        if (component._permHandler) {
            document.removeEventListener("click", component._permHandler, true);
            component._permHandler = null;
        }
        try {
            if (component._audioCtx) { component._audioCtx.close(); }
        } catch (e) { /* ignore */ }
        component._audioCtx = null;
    }
})