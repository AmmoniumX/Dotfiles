import QtQuick
import "../"
import "../services"

ModuleItem {
    id: root

    readonly property bool present: BatteryService.present
    readonly property int capacity: BatteryService.capacity
    readonly property string status: BatteryService.status
    property bool charging: status === "Charging"
    property bool critical: present && capacity <= 15 && !charging
    property bool blinkOn: true

    Theme { id: theme }
    Icons { id: icons }

    visible: present
    interactive: false
    text: icons.battery[Math.min(4, Math.max(0, Math.floor(capacity / 20)))]
        + " " + String(capacity).padStart(3, " ") + "%"

    fg: critical ? (blinkOn ? "#bf616a" : "#ed8796")
        : charging ? "#81a1c1"
        : "#d8dee9"

    Timer {
        interval: 500
        running: root.critical
        repeat: true
        onTriggered: root.blinkOn = !root.blinkOn
    }
}
