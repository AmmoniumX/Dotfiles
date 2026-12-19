import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import "../"

// Answers xdg-desktop-portal-gnome's global shortcut requests via the qs-global-shortcuts daemon.
Scope {
    id: root

    property var prompt: null
    property var draftKeys: ({})
    property string capturingId: ""

    readonly property var shortcuts: prompt?.shortcuts ?? []
    readonly property bool configuring: prompt?.kind === "configure"
    readonly property string appName: {
        if (!prompt)
            return "";
        // Read so the binding re-runs once the async desktop entry scan lands.
        DesktopEntries.applications.values;
        return (DesktopEntries.byId(prompt.appId) ?? DesktopEntries.heuristicLookup(prompt.appId))?.name ?? prompt.appId;
    }

    readonly property var namedKeys: ({
            [Qt.Key_Space]: "space",
            [Qt.Key_Return]: "Return",
            [Qt.Key_Enter]: "KP_Enter",
            [Qt.Key_Tab]: "Tab",
            [Qt.Key_Print]: "Print",
            [Qt.Key_Home]: "Home",
            [Qt.Key_End]: "End",
            [Qt.Key_PageUp]: "Page_Up",
            [Qt.Key_PageDown]: "Page_Down",
            [Qt.Key_Insert]: "Insert",
            [Qt.Key_Delete]: "Delete",
            [Qt.Key_Left]: "Left",
            [Qt.Key_Right]: "Right",
            [Qt.Key_Up]: "Up",
            [Qt.Key_Down]: "Down",
            [Qt.Key_Comma]: "comma",
            [Qt.Key_Period]: "period",
            [Qt.Key_Slash]: "slash",
            [Qt.Key_Backslash]: "backslash",
            [Qt.Key_Semicolon]: "semicolon",
            [Qt.Key_Apostrophe]: "apostrophe",
            [Qt.Key_BracketLeft]: "bracketleft",
            [Qt.Key_BracketRight]: "bracketright",
            [Qt.Key_Minus]: "minus",
            [Qt.Key_Equal]: "equal",
            [Qt.Key_QuoteLeft]: "grave",
            [Qt.Key_MediaPlay]: "XF86AudioPlay",
            [Qt.Key_MediaNext]: "XF86AudioNext",
            [Qt.Key_MediaPrevious]: "XF86AudioPrev"
        })
    readonly property var modifierKeys: [Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_AltGr, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R]

    function applyState(line) {
        let state;
        try {
            state = JSON.parse(line);
        } catch (e) {
            console.warn("global shortcuts: bad state line", line);
            return;
        }
        const next = state.prompts?.[0] ?? null;
        if (next?.token === prompt?.token)
            return;
        prompt = next;
        draftKeys = ({});
        capturingId = "";
    }

    function keyFor(shortcut) {
        return draftKeys[shortcut.id] ?? shortcut.triggers?.[0] ?? "";
    }

    function setKey(shortcutId, key) {
        const keys = Object.assign({}, draftKeys);
        keys[shortcutId] = key;
        draftKeys = keys;
    }

    function send(command) {
        daemon.write(JSON.stringify(command) + "\n");
    }

    function submit() {
        send({
            "op": "submit",
            "token": prompt.token,
            "shortcuts": shortcuts.map(shortcut => {
                const key = keyFor(shortcut);
                return {
                    "id": shortcut.id,
                    "triggers": key ? [key] : []
                };
            })
        });
    }

    function cancel() {
        send({
            "op": "cancel",
            "token": prompt.token
        });
    }

    function keyName(event) {
        const key = event.key;
        if (key >= Qt.Key_A && key <= Qt.Key_Z)
            return String.fromCharCode(key).toLowerCase();
        if (key >= Qt.Key_0 && key <= Qt.Key_9)
            return String.fromCharCode(key);
        if (key >= Qt.Key_F1 && key <= Qt.Key_F35)
            return "F" + (key - Qt.Key_F1 + 1);
        return namedKeys[key] ?? "";
    }

    function captureKey(event) {
        if (modifierKeys.includes(event.key))
            return;
        if (event.key === Qt.Key_Escape) {
            capturingId = "";
            return;
        }
        if (event.key === Qt.Key_Backspace && event.modifiers === Qt.NoModifier) {
            setKey(capturingId, "");
            capturingId = "";
            return;
        }
        const name = keyName(event);
        if (!name)
            return;
        const parts = [];
        if (event.modifiers & Qt.MetaModifier)
            parts.push("Super");
        if (event.modifiers & Qt.ControlModifier)
            parts.push("Ctrl");
        if (event.modifiers & Qt.AltModifier)
            parts.push("Alt");
        if (event.modifiers & Qt.ShiftModifier)
            parts.push("Shift");
        parts.push(name);
        setKey(capturingId, parts.join("+"));
        capturingId = "";
    }

    Process {
        id: daemon

        command: [Quickshell.env("HOME") + "/.local/bin/qs-global-shortcuts"]
        running: true
        stdinEnabled: true

        stdout: SplitParser {
            onRead: data => root.applyState(data)
        }

        onExited: (exitCode, exitStatus) => {
            root.prompt = null;
            console.warn("global shortcuts: daemon exited with code", exitCode);
        }
    }

    Theme {
        id: theme
    }

    component DialogButton: Rectangle {
        id: button

        // Inline components cannot see the enclosing file's ids.
        readonly property Theme theme: Theme {}
        property string label
        property color accent: theme.text
        signal clicked

        implicitWidth: buttonText.implicitWidth + 24
        implicitHeight: buttonText.implicitHeight + 12
        radius: theme.pillRadius
        color: buttonArea.containsMouse ? theme.crust : theme.mantle
        border.color: accent
        border.width: 1

        Text {
            id: buttonText
            anchors.centerIn: parent
            text: button.label
            color: button.accent
            font.family: theme.fontFamily
            font.pixelSize: theme.fontSize
        }

        MouseArea {
            id: buttonArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: button.clicked()
        }
    }

    PanelWindow {
        visible: root.prompt !== null
        color: "transparent"
        implicitWidth: card.implicitWidth
        implicitHeight: card.implicitHeight

        WlrLayershell.namespace: "global-shortcuts"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
        exclusionMode: ExclusionMode.Ignore

        Rectangle {
            id: card

            readonly property int padding: 20

            implicitWidth: Math.max(420, content.implicitWidth + padding * 2)
            implicitHeight: content.implicitHeight + padding * 2
            radius: theme.pillRadius * 2
            color: theme.base
            border.color: theme.lavender
            border.width: 1
            focus: true

            Keys.onPressed: event => {
                event.accepted = true;
                if (root.capturingId) {
                    root.captureKey(event);
                    return;
                }
                if (event.key === Qt.Key_Escape)
                    root.cancel();
                else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                    root.submit();
            }

            Column {
                id: content

                x: card.padding
                y: card.padding
                width: card.width - card.padding * 2
                spacing: 12

                Text {
                    width: parent.width
                    text: root.configuring ? "Shortcuts for " + root.appName : root.appName + " wants global shortcuts"
                    color: theme.text
                    font.family: theme.fontFamily
                    font.pixelSize: theme.fontSize + 2
                    font.bold: true
                    wrapMode: Text.Wrap
                }

                Repeater {
                    model: root.shortcuts

                    Rectangle {
                        id: row

                        required property var modelData
                        readonly property bool capturing: root.capturingId === modelData.id
                        readonly property string key: root.keyFor(modelData)

                        width: content.width
                        implicitHeight: rowLayout.implicitHeight + 16
                        radius: theme.pillRadius
                        color: theme.mantle

                        Row {
                            id: rowLayout

                            anchors.fill: parent
                            anchors.margins: 8
                            spacing: 12

                            Text {
                                width: parent.width - keyButton.width - parent.spacing
                                anchors.verticalCenter: parent.verticalCenter
                                text: row.modelData.description || row.modelData.id
                                color: theme.text
                                font.family: theme.fontFamily
                                font.pixelSize: theme.fontSize
                                elide: Text.ElideRight
                            }

                            DialogButton {
                                id: keyButton

                                anchors.verticalCenter: parent.verticalCenter
                                label: row.capturing ? "Press keys…" : (row.key || "Unassigned")
                                accent: row.capturing ? theme.yellow : (row.key ? theme.blue : theme.peach)
                                onClicked: root.capturingId = row.capturing ? "" : row.modelData.id
                            }
                        }
                    }
                }

                Text {
                    width: parent.width
                    text: root.capturingId ? "Esc stops recording, Backspace clears the shortcut." : "Click a shortcut to change it."
                    color: theme.lavender
                    font.family: theme.fontFamily
                    font.pixelSize: theme.fontSize - 2
                    wrapMode: Text.Wrap
                }

                Row {
                    anchors.right: parent.right
                    spacing: 8

                    DialogButton {
                        label: root.configuring ? "Cancel" : "Deny"
                        accent: theme.red
                        onClicked: root.cancel()
                    }

                    DialogButton {
                        label: root.configuring ? "Save" : "Allow"
                        accent: theme.green
                        onClicked: root.submit()
                    }
                }
            }
        }
    }
}
