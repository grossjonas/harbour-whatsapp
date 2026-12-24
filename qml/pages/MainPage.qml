import QtQuick 2.6
import Sailfish.Silica 1.0
import Sailfish.WebView 1.0
import Nemo.DBus 2.0
import Nemo.Notifications 1.0

WebViewPage {
    id: page
    allowedOrientations: Orientation.All

    readonly property string userAgent:    "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36"
    readonly property string whatsappUrl:  "https://web.whatsapp.com"

    property bool isLoading: true
    property bool hasError:  false
    property string errorText: ""
    property bool webReady:  false
    property var  unreadChats: []   // [{name, count}] from DOM

    // ── DBus: app daemon ───────────────────────────────────────────
    DBusInterface {
        id: daemonDbus
        service: 'net.maxyt.WhatsApp'
        path:    '/net/maxyt/WhatsApp'
        iface:   'net.maxyt.WhatsApp'
        bus:     DBus.SessionBus
        Component.onCompleted: call('SetAppActive', [true])
    }

    // ── DBus: MCE – prevent screen blanking ───────────────────────
    DBusInterface {
        id: mceDbus
        service: 'com.nokia.mce'
        path:    '/com/nokia/mce/request'
        iface:   'com.nokia.mce.request'
        bus:     DBus.SystemBus
    }

    // Calls MCE every 25 s while keepScreenOn is active and app is in foreground
    Timer {
        id: keepScreenTimer
        interval: 25000
        repeat:   true
        running:  appWindow.keepScreenOn && appWindow.applicationActive
        onTriggered: mceDbus.call('req_display_blanking_pause', [])
        onRunningChanged: {
            if (running) mceDbus.call('req_display_blanking_pause', [])
        }
    }

    // ── Sailfish notification ──────────────────────────────────────
    Notification {
        id: waNotification
        appName:  "WhatsApp"
        appIcon:  "harbour-whatsapp"
        category: "x-nemo.messaging.im"
        remoteActions: [{
            "name":        "default",
            "displayName": "Open",
            "icon":        "harbour-whatsapp",
            "service":     "net.maxyt.WhatsApp",
            "path":        "/net/maxyt/WhatsApp",
            "iface":       "net.maxyt.WhatsApp",
            "method":      "Activate",
            "arguments":   []
        }]
    }

    function sendNotification(unread, prev) {
        var diff = unread - prev
        if (diff <= 0) return
        waNotification.summary   = "WhatsApp"
        waNotification.itemCount = unread

        // Build body from chat names if available, else fallback
        if (unreadChats.length > 0) {
            var names = []
            for (var i = 0; i < Math.min(unreadChats.length, 3); i++) {
                var c = unreadChats[i]
                names.push(c.count > 1 ? c.name + " (" + c.count + ")" : c.name)
            }
            waNotification.body = names.join(", ")
        } else {
            waNotification.body = diff === 1
                ? qsTr("You have 1 new message")
                : qsTr("You have %1 new messages").arg(diff)
        }
        waNotification.publish()
    }


    // ── App lifecycle ──────────────────────────────────────────────
    Connections {
        target: appWindow
        onApplicationActiveChanged: {
            if (appWindow.applicationActive) {
                daemonDbus.call('SetAppActive', [true])
                waNotification.close()
                // Handle cover reload action
                if (appWindow.pendingReload && webReady) {
                    webView.reload()
                    appWindow.pendingReload = false
                }
            } else {
                daemonDbus.call('SetAppActive', [false])
            }
        }
        // Apply font size whenever setting changes
        onFontSizeChanged: {
            applyFontSize()
        }
    }

    // ── Pull-down menu ─────────────────────────────────────────────
    SilicaPullDownMenu {
        MenuItem {
            text: qsTr("Settings")
            onClicked: pageStack.push(Qt.resolvedUrl("SettingsPage.qml"))
        }
        MenuItem {
            text: qsTr("Reload")
            onClicked: webView.reload()
        }
        MenuItem {
            text: qsTr("Open in Browser")
            onClicked: Qt.openUrlExternally(whatsappUrl)
        }
        MenuItem {
            text: qsTr("About")
            onClicked: pageStack.push(Qt.resolvedUrl("AboutPage.qml"))
        }
    }

    // ── Background ─────────────────────────────────────────────────
    Rectangle {
        anchors.fill: parent
        color: "#111B21"
    }

    // ── Loading overlay ────────────────────────────────────────────
    Rectangle {
        id: loadingOverlay
        anchors.fill: parent
        color: "#111B21"
        z: 10
        visible: opacity > 0
        opacity: isLoading && !hasError ? 1.0 : 0.0
        Behavior on opacity { FadeAnimation { duration: 350 } }

        Column {
            anchors.centerIn: parent
            spacing: Theme.paddingLarge * 1.5

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 96; height: 96; radius: 48
                color: "#25D366"
                SequentialAnimation on scale {
                    running: isLoading
                    loops: Animation.Infinite
                    NumberAnimation { to: 1.08; duration: 800; easing.type: Easing.InOutSine }
                    NumberAnimation { to: 1.0;  duration: 800; easing.type: Easing.InOutSine }
                }
                Label {
                    anchors.centerIn: parent
                    text: "✓✓"
                    font.pixelSize: 34
                    color: "white"
                    font.bold: true
                }
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "WhatsApp"
                font.pixelSize: Theme.fontSizeExtraLarge
                color: "#E9EDEF"
                font.bold: true
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Connecting...")
                color: "#8696A0"
                font.pixelSize: Theme.fontSizeSmall
            }

            BusyIndicator {
                anchors.horizontalCenter: parent.horizontalCenter
                running: isLoading && !hasError
                size: BusyIndicatorSize.Medium
            }
        }
    }

    // ── Error overlay ──────────────────────────────────────────────
    Rectangle {
        id: errorOverlay
        anchors.fill: parent
        color: "#111B21"
        z: 10
        visible: hasError

        Column {
            anchors.centerIn: parent
            spacing: Theme.paddingLarge
            width: parent.width - Theme.paddingLarge * 4

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "⚠"
                font.pixelSize: 72
                color: "#FF6B6B"
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("No connection")
                font.pixelSize: Theme.fontSizeLarge
                color: "#E9EDEF"
                font.bold: true
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: errorText !== ""
                    ? errorText
                    : qsTr("Could not reach WhatsApp Web.\nPlease check your internet connection.")
                color: "#8696A0"
                font.pixelSize: Theme.fontSizeSmall
                wrapMode: Text.WordWrap
                horizontalAlignment: Text.AlignHCenter
                width: parent.width
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: parent.width * 0.75
                height: Theme.itemSizeMedium
                radius: height / 2
                color: retryArea.pressed ? "#1DA851" : "#25D366"
                Behavior on color { ColorAnimation { duration: 100 } }

                Label {
                    anchors.centerIn: parent
                    text: qsTr("Try again")
                    color: "white"
                    font.bold: true
                    font.pixelSize: Theme.fontSizeMedium
                }
                MouseArea {
                    id: retryArea
                    anchors.fill: parent
                    onClicked: {
                        hasError  = false
                        isLoading = true
                        webView.stop()
                        webView.url = "about:blank"
                        webView.url = whatsappUrl
                    }
                }
            }
        }
    }

    // ── Notification delay timer (waits for DOM chat-name read) ──────
    Timer {
        id: notifyTimer
        interval: 1500
        repeat:   false
        property int pendingUnread: 0
        property int pendingPrev:   0
        onTriggered: sendNotification(pendingUnread, pendingPrev)
    }

    // ── Error watchdog (Sailfish.WebView has no load-failed signal) ────
    Timer {
        id: errorTimeout
        interval: 20000
        onTriggered: {
            if (isLoading && !webReady) {
                hasError = true
                errorText = ""
            }
        }
    }

    // ── WebView (native Sailfish.WebView / Gecko) ──────────────────────
    WebView {
        id: webView
        anchors.fill: parent
        url: whatsappUrl
        httpUserAgent: userAgent
        // Pause rendering while the app is in the background; the daemon
        // keeps notifications working independently of this view.
        active: appWindow.applicationActive

        // NOTE: WebView.qml defines its own onLoadingChanged/onRecvAsyncMessage
        // handlers internally (selection, pickers, crash recovery), so all our
        // hooks go through Connections instead of overriding them.
        Connections {
            target: webView

            onLoadingChanged: {
                if (webView.loading) {
                    isLoading = true
                    hasError  = false
                    errorTimeout.restart()
                } else if (!webView.domContentLoaded) {
                    // Finished loading without DOM ready → offline / DNS failure
                    isLoading = false
                    if (!webReady) {
                        hasError = true
                        errorText = ""
                    }
                }
            }

            onDomContentLoadedChanged: {
                if (webView.domContentLoaded) {
                    isLoading = false
                    hasError  = false
                    webReady  = true
                    errorTimeout.stop()
                    startFrameScript()
                    applyFontSize()
                }
            }

            onTitleChanged: {
                handleTitle(webView.title)
            }

            onRecvAsyncMessage: {
                if (message === "wa:unreadChats" && appWindow.unreadCount > 0) {
                    try {
                        var chats = JSON.parse(data)
                        if (chats && chats.length > 0) {
                            unreadChats = chats
                            // Forward to daemon for richer notification bodies
                            daemonDbus.call('UpdateUnreadWithChats',
                                [appWindow.unreadCount, JSON.stringify(chats)])
                        }
                    } catch (e) {}
                }
            }
        }
    }

    // ── Frame script / engine messaging helpers ─────────────────────────
    property bool _frameScriptLoaded: false

    function startFrameScript() {
        if (_frameScriptLoaded) return
        _frameScriptLoaded = true
        webView.loadFrameScript(Qt.resolvedUrl("wa-framescript.js"))
        webView.addMessageListener("wa:unreadChats")
    }

    function applyFontSize() {
        if (!webReady) return
        // Engine-level text zoom — same channel the Sailfish browser uses
        webView.sendAsyncMessage("embedui:textZoom",
                                 { "zoom": appWindow.fontSize / 16.0 })
    }

    function handleTitle(newTitle) {
        appWindow.pageTitle = newTitle
        var match     = newTitle.match(/^\((\d+)\)/)
        var newCount  = match ? parseInt(match[1]) : 0
        var prevCount = appWindow.unreadCount
        appWindow.unreadCount = newCount
        daemonDbus.call('UpdateUnreadCount', [newCount])
        if (!appWindow.applicationActive && newCount > prevCount) {
            // Small delay so the frame script can deliver chat names first
            notifyTimer.pendingUnread = newCount
            notifyTimer.pendingPrev   = prevCount
            notifyTimer.restart()
        } else if (newCount === 0) {
            unreadChats = []
        }
    }

    // ── Left-edge swipe zone (Sailfish-style back gesture) ─────────
    // Thin transparent strip on the left — swipe right to go back
    MouseArea {
        id: leftEdgeSwipe
        width:  Theme.paddingLarge * 1.5   // ~30 px
        anchors {
            left:   parent.left
            top:    parent.top
            bottom: parent.bottom
        }
        z: 50   // above WebView, below overlays
        enabled: webView.canGoBack

        property real startX: 0

        onPressed:  startX = mouseX
        onReleased: {
            var dx = mouseX - startX
            if (dx > Theme.itemSizeSmall && webView.canGoBack) {
                webView.goBack()
            }
        }

        // Visual hint: subtle green glow when active
        Rectangle {
            anchors.fill: parent
            color: "transparent"
            border.color: "#25D366"
            border.width: leftEdgeSwipe.pressed ? 2 : 0
            opacity: 0.6
            Behavior on border.width { NumberAnimation { duration: 80 } }
        }
    }

    // ── Hardware back button ───────────────────────────────────────
    Keys.enabled: true
    Keys.onReleased: {
        if (event.key === Qt.Key_Back && webView.canGoBack) {
            webView.goBack()
            event.accepted = true
        }
    }

    // ── Privacy screen ─────────────────────────────────────────────
    // Shown immediately when app leaves foreground and privacy mode is on.
    // Prevents WA content from appearing in the cover thumbnail / task switcher.
    Rectangle {
        id: privacyOverlay
        anchors.fill: parent
        z: 200
        color: "#111B21"
        visible: !appWindow.applicationActive && appWindow.privacyMode

        Column {
            anchors.centerIn: parent
            spacing: Theme.paddingLarge

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: 88; height: 88; radius: 44
                color: "#1A2A35"
                border.color: "#25D366"
                border.width: 2

                Label {
                    anchors.centerIn: parent
                    text: "🔒"
                    font.pixelSize: 36
                }
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: "WhatsApp"
                color: "#E9EDEF"
                font.pixelSize: Theme.fontSizeLarge
                font.bold: true
            }

            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: qsTr("Content hidden")
                color: "#8696A0"
                font.pixelSize: Theme.fontSizeSmall
            }
        }
    }
}