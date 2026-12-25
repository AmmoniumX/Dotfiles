pragma Singleton

import Quickshell

Singleton {
    id: root

    property int value: 0

    ScriptWatcher {
        script: "backlight.sh"
        onLineReceived: (line) => root.value = parseInt(line) || 0
    }
}
