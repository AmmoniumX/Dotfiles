pragma Singleton

import Quickshell

Singleton {
    id: root

    property int value: 0

    ScriptWatcher {
        script: "cpu.sh"
        onLineReceived: (line) => root.value = parseInt(line) || 0
    }
}
