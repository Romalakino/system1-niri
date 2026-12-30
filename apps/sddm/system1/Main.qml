import QtQuick
import QtQuick.Controls.Basic as C

Rectangle {
    id: root
    width: 1920
    height: 1080
    color: root.paper
    property bool busy: false
    property string errorText: ""
    property date now: new Date()
    property int mode: 0
    readonly property bool day: mode === 0 ? daylight(now) : mode === 1
    readonly property color paper: day ? "#e6e6e6" : "#000"
    readonly property color ink: day ? "#111" : "#fff"
    readonly property color line: day ? "#767676" : "#555"
    readonly property color surface: day ? "#d9d9d9" : "#080808"
    readonly property color red: day ? "#bc0010" : "#ff3939"
    // A standalone greeter cannot rely on a logged-in desktop.
    function daylight(d) {
        return d.getHours() >= 7 && d.getHours() < 19
    }
    FontLoader { id: face; source: "DepartureMono-Regular.otf" }
    Timer { running: true; repeat: true; interval: 1000; onTriggered: root.now = new Date() }
    Image { anchors.fill: parent; source: root.day ? "day.png" : "night.png"; fillMode: Image.PreserveAspectCrop; smooth: false }
    function submit() {
        if (busy) return
        if (!user.text.trim()) { user.forceActiveFocus(); return }
        if (session.currentIndex < 0) { errorText = "Нет доступных сеансов"; return }
        errorText = ""
        busy = true
        sddm.login(user.text.trim(), pass.text, session.currentIndex)
    }
    Connections {
        target: sddm
        function onLoginFailed() {
            root.busy = false
            pass.clear()
            root.errorText = "Ошибка входа. Попробуй ещё раз."
            pass.forceActiveFocus()
        }
        function onLoginSucceeded() { pass.clear() }
    }
    component Label: Text {
        color: root.ink; font.family: face.name; font.pixelSize: 14
        verticalAlignment: Text.AlignVCenter
    }
    component Key: C.Button {
        id: key
        property bool primary: false
        hoverEnabled: true
        height: 38
        contentItem: Label {
            text: key.text
            color: key.primary ? "white" : (key.hovered ? root.paper : root.ink)
            horizontalAlignment: Text.AlignHCenter
        }
        background: Rectangle {
            color: key.primary ? (key.hovered ? "#96000c" : "#c60000") : (key.hovered ? root.ink : root.surface)
            border.color: key.visualFocus ? root.ink : (key.primary ? "#f00" : root.line)
        }
    }
    component Field: C.TextField {
        id: field
        width: form.width; height: 44
        leftPadding: 13; rightPadding: 13
        color: root.ink; selectionColor: "#c00"; selectedTextColor: "white"
        font.family: face.name; font.pixelSize: 16
        readOnly: root.busy
        background: Rectangle { color: root.day ? "#ededed" : "#0b0b0b"; border.color: field.activeFocus ? root.red : root.line }
    }
    Rectangle {
        id: card
        width: Math.min(404, root.width-32); height: sddm.canReboot || sddm.canPowerOff ? 418 : 372
        anchors.centerIn: parent
        scale: Math.min(1, (root.height-12)/height)
        color: root.paper; border.color: root.day ? "#222" : "#aaa"
        Rectangle {
            x: 1; y: 1; width: parent.width-2; height: 36; color: root.ink
            Rectangle { x: 12; y: 11; width: 14; height: 14; color: root.red }
            Label { x: 36; height: parent.height; text: "SYSTEM-1"; color: root.paper }
            Label { anchors.right: parent.right; anchors.rightMargin: 13; height: parent.height; color: root.paper; text: Qt.formatDate(root.now, "dd.MM.yyyy") }
        }
        Item {
            id: form
            x: 26; y: 52; width: parent.width - 52; height: 350
            Label { text: Qt.formatTime(root.now,"HH:mm"); font.pixelSize: 42 }
            Key {
                width: 82; height: 30; y: 11; anchors.right: parent.right
                anchors.rightMargin: lang.visible ? 70 : 0
                text: ["Авто", "День", "Ночь"][root.mode]
                onClicked: {
                    root.mode = root.mode === 0 ? (root.day ? 2 : 1) : (root.mode === 1 ? 2 : 1)
                    if (root.day === root.daylight(root.now)) root.mode = 0
                    pass.forceActiveFocus()
                }
            }
            Key {
                id: lang; width: 62; height: 30; y: 11; anchors.right: parent.right
                visible: keyboard.enabled && keyboard.layouts.length > 1
                text: keyboard.layouts[keyboard.currentLayout] ? (keyboard.layouts[keyboard.currentLayout].shortName || "KB").toUpperCase() : "KB"
                onClicked: { keyboard.currentLayout = (keyboard.currentLayout+1)%keyboard.layouts.length; pass.forceActiveFocus() }
            }
            Label { y: 65; text: "Пользователь"; color: root.day ? "#333" : "#ccc" }
            Field { id: user; y: 89; text: userModel.lastUser || ""; onAccepted: pass.forceActiveFocus() }
            Label { y: 149; text: "Пароль"; color: root.day ? "#333" : "#ccc" }
            Label { y: 149; anchors.right: parent.right; text: keyboard.capsLock ? "CAPS LOCK" : ""; color: root.red }
            Field { id: pass; y: 173; echoMode: TextInput.Password; onAccepted: root.submit() }
            Label { y: 224; width: parent.width; text: root.errorText; color: root.red; font.pixelSize: 13 }
            C.ComboBox {
                id: session; y: 251; width: parent.width*0.42; height: 44
                model: sessionModel; textRole: "name"
                currentIndex: sessionModel.lastIndex >= 0 && sessionModel.lastIndex < count ? sessionModel.lastIndex : (count ? 0 : -1)
                font.family: face.name; font.pixelSize: 14
                palette { base: root.paper; window: root.surface; text: root.ink; buttonText: root.ink; highlight: "#c00"; highlightedText: "white" }
                contentItem: Label { leftPadding: 7; text: session.displayText; elide: Text.ElideRight }
                background: Rectangle { color: root.surface; border.color: session.activeFocus ? root.red : root.line }
                indicator: Label { x: session.width-24; height: session.height; text: "⌄" }
            }
            Key { y: 251; anchors.right: parent.right; width: parent.width-session.width-10; height: 44; primary: true
                text: root.busy ? "Вход…" : "Войти  →"; enabled: !root.busy; onClicked: root.submit() }
            Key { y: 312; width: parent.width/2-5; visible: sddm.canReboot; text: "Перезагрузка"; onClicked: sddm.reboot() }
            Key { y: 312; anchors.right: parent.right; width: parent.width/2-5; visible: sddm.canPowerOff; text: "Выключить"; onClicked: sddm.powerOff() }
        }
    }
    Component.onCompleted: Qt.callLater(function() { if (user.text.length) pass.forceActiveFocus(); else user.forceActiveFocus() })
}
