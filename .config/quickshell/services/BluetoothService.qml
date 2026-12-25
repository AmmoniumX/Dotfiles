pragma Singleton

import Quickshell

Singleton {
    id: root

    // One of "off", "on" or "connected".
    property string status: "off"

    ScriptWatcher {
        script: "bluetooth.sh"
        onLineReceived: (line) => root.status = line || "off"
    }
}
