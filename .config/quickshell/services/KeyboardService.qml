pragma Singleton

import Quickshell

Singleton {
    id: root

    property string layout: ""

    ScriptWatcher {
        script: "keyboard.sh"
        onLineReceived: (line) => root.layout = line
    }
}
