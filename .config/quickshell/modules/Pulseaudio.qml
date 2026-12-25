import Quickshell.Io
import "../"
import "../services"

ModuleItem {
    id: root

    readonly property int volume: AudioService.volume
    readonly property bool muted: AudioService.muted

    Theme { id: theme }
    Icons { id: icons }

    fg: muted ? "#3b4252" : theme.flamingo
    text: muted
        ? icons.volumeMuted + " muted"
        : (volume < 50 ? icons.volumeLow : icons.volumeHigh) + " " + String(volume).padStart(3, " ") + "%"

    Process {
        id: pavucontrolProc
        command: ["pavucontrol"]
    }
    Process {
        id: upProc
        command: ["pamixer", "-ui", "2"]
    }
    Process {
        id: downProc
        command: ["pamixer", "-ud", "2"]
    }

    onClicked: pavucontrolProc.startDetached()
    onWheelUp: upProc.startDetached()
    onWheelDown: downProc.startDetached()
}
