/*
 * harbour-whatsapp frame script for Sailfish.WebView (Gecko/embedlite).
 *
 * Loaded via WebView.loadFrameScript(Qt.resolvedUrl(...)) from MainPage.qml.
 * Runs in privileged frame-script scope: `content` is the page window,
 * `docShell` the frame docShell, `sendAsyncMessage`/`addMessageListener`
 * talk to the QML side (same conventions as the Sailfish browser).
 */

(function () {
    "use strict";

    var TWEAKS_CSS =
        "*{-webkit-tap-highlight-color:rgba(37,211,102,0.2)!important;}" +
        "html{scroll-behavior:smooth;}";

    var pollTimer = null;

    function isMainFrame() {
        try {
            return content && content.window === content.top;
        } catch (e) {
            return false;
        }
    }

    function injectTweaks(doc) {
        try {
            if (!doc.getElementById("harbour-whatsapp-tweaks")) {
                var s = doc.createElement("style");
                s.id = "harbour-whatsapp-tweaks";
                s.textContent = TWEAKS_CSS;
                (doc.head || doc.documentElement).appendChild(s);
            }
        } catch (e) {}

        try {
            // Disable the web Notification API — notifications are handled
            // natively via the app's daemon; avoid double notifications.
            content.wrappedJSObject.Notification = undefined;
        } catch (e) {}
    }

    function readUnreadChats() {
        try {
            var doc = content.document;
            injectTweaks(doc);

            var results = [];
            var items = doc.querySelectorAll("[data-testid='cell-frame-container']");
            for (var i = 0; i < items.length && results.length < 5; i++) {
                var badge = items[i].querySelector(
                    "[data-testid='icon-unread-count'], " +
                    "[aria-label*='unread'], " +
                    ".unread-count");
                if (!badge) continue;

                var nameEl = items[i].querySelector(
                    "[data-testid='cell-frame-title'] span, .DgN7A span");
                var name = nameEl ? nameEl.innerText.trim() : "";
                var cnt = parseInt(badge.innerText, 10) || 1;
                if (name) results.push({ name: name, count: cnt });
            }

            sendAsyncMessage("wa:unreadChats", JSON.stringify(results));
        } catch (e) {}
    }

    function startPolling() {
        if (pollTimer !== null) return;
        readUnreadChats();
        pollTimer = setInterval(readUnreadChats, 4000);
    }

    function whenReady() {
        if (!isMainFrame()) return;
        var doc = content.document;
        if (doc && doc.body) {
            startPolling();
        } else {
            setTimeout(whenReady, 500);
        }
    }

    // Engine-level text zoom (same message the Sailfish browser's
    // TextZoomController uses)
    addMessageListener("embedui:textZoom", function (message) {
        var data = message.data || message.json || {};
        var zoom = Number(data.zoom);
        if (!isFinite(zoom) || zoom <= 0) zoom = 1.0;
        try {
            docShell.browsingContext.textZoom = zoom;
        } catch (e) {}
    });

    whenReady();
})();
