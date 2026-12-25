import "../"
import "../services"

ModuleItem {
    id: root

    readonly property string layout: KeyboardService.layout

    Theme { id: theme }
    Icons { id: icons }

    interactive: false
    fg: theme.flamingo
    text: icons.keyboard + " " + layout
}
