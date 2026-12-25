pragma Singleton

import Quickshell

Singleton {
    id: root

    // One of "wifi", "ethernet" or "disconnected".
    property string status: "disconnected"
    property string name: ""

    ScriptWatcher {
        script: "network.sh"
        onLineReceived: (line) => {
            const parts = line.split("|");
            root.status = parts[0] || "disconnected";
            root.name = parts[1] || "";
        }
    }
}
