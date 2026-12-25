import Quickshell.Io
import "../"
import "../services"

ModuleItem {
    id: root

    readonly property int value: CpuService.value

    Theme { id: theme }
    Icons { id: icons }

    fg: theme.sky
    text: icons.cpu + " " + String(value).padStart(3, " ") + "%"

    Process {
        id: htopProc
        command: ["kitty", "htop"]
    }

    onClicked: htopProc.startDetached()
}
