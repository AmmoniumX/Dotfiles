import Quickshell.Io
import "../"
import "../services"

ModuleItem {
    id: root

    readonly property int value: BacklightService.value

    Theme { id: theme }
    Icons { id: icons }

    fg: theme.yellow
    text: icons.backlight + " " + String(value).padStart(3, " ") + "%"

    Process {
        id: upProc
        command: ["brightnessctl", "-c", "backlight", "set", "+5%"]
    }
    Process {
        id: downProc
        command: ["brightnessctl", "-c", "backlight", "set", "5%-"]
    }

    onWheelUp: upProc.startDetached()
    onWheelDown: downProc.startDetached()
}
