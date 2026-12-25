pragma Singleton

import Quickshell

Singleton {
    id: root

    property bool present: false
    property int capacity: 0
    property string status: ""

    ScriptWatcher {
        script: "battery.sh"
        onLineReceived: (line) => {
            const parts = line.split("|");
            root.present = parts[0] !== "";
            root.capacity = parseInt(parts[0]) || 0;
            root.status = parts[1] || "";
        }
    }
}
