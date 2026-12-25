pragma Singleton

import Quickshell

Singleton {
    id: root

    property int volume: 0
    property bool muted: false

    ScriptWatcher {
        script: "pulseaudio.sh"
        onLineReceived: (line) => {
            const parts = line.split("|");
            root.volume = parseInt(parts[0]) || 0;
            root.muted = parts[1] === "true";
        }
    }
}
