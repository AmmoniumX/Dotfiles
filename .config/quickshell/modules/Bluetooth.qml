import Quickshell.Io
import "../"
import "../services"

ModuleItem {
    id: root

    readonly property string state: BluetoothService.status

    Icons { id: icons }

    text: icons.bluetooth + " " + (state === "connected" ? "on" : state)

    Process {
        id: blueberryProc
        command: ["blueberry"]
    }

    onClicked: blueberryProc.startDetached()
}
