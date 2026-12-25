import Quickshell.Io
import "../"
import "../services"

ModuleItem {
    id: root

    readonly property string state: NetworkService.status
    readonly property string name: NetworkService.name

    Theme { id: theme }
    Icons { id: icons }

    fg: state === "disconnected" ? "#bf616a" : theme.green

    function truncate(s) {
        return s.length > 15 ? s.substring(0, 15) : s;
    }

    text: state === "wifi" ? icons.networkWifi + "  " + truncate(name)
        : state === "ethernet" ? icons.networkEthernet + "  Wired"
        : icons.networkDisconnected + "  Disconnected"

    Process {
        id: guiProc
        command: ["nm-wayland"]
    }

    onClicked: guiProc.startDetached()
}
