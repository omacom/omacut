import QtQuick
import QtQuick.Controls

// A dialog button the way Omarchy's apps draw them (Omawrite's square dialog
// buttons, as Plain uses them): the window's corners, capped small, a bright
// border on the one with focus, and the accent on the primary one. Its
// mnemonic letter is underlined, and that letter presses it, with or without
// Alt: no dialog here has a text field for the bare letter to type into.
Button {
    id: control
    property bool primary: false
    property string mnemonic: ""

    leftPadding: 16
    rightPadding: 16
    topPadding: 8
    bottomPadding: 8
    Keys.onReturnPressed: clicked()
    Keys.onEnterPressed: clicked()

    // StyledText would otherwise treat &, < and > in a translation as markup.
    function escapeStyled(value) {
        return value.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    }

    // The mnemonic underlined at its first match, either case. A translation
    // that does not contain that letter still has to show it (plain#10): the
    // key is the same one the English label uses, drawn after the words.
    readonly property string formattedText: {
        if (!mnemonic.length)
            return escapeStyled(text)
        var at = text.toLowerCase().indexOf(mnemonic.toLowerCase())
        if (at < 0)
            return escapeStyled(text) + " (<u>" + escapeStyled(mnemonic) + "</u>)"
        return escapeStyled(text.slice(0, at)) + "<u>" + escapeStyled(text.charAt(at)) + "</u>" + escapeStyled(text.slice(at + 1))
    }

    contentItem: Label {
        text: control.formattedText
        textFormat: Text.StyledText
        color: control.primary ? theme.accentForeground : "white"
        font.pixelSize: Math.round(13 * theme.textScale)
        font.weight: Font.DemiBold
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
    }
    background: Rectangle {
        implicitWidth: 88
        implicitHeight: 34
        radius: Math.min(4, theme.radius)
        color: control.primary
            ? Qt.darker(theme.accent, control.down ? 1.2 : control.hovered ? 1.08 : 1)
            : control.down ? "#3c3c40" : control.hovered ? "#35353a" : "#2c2c2f"
        border.width: control.activeFocus ? 2 : 1
        border.color: control.activeFocus ? "white"
            : control.primary ? Qt.darker(theme.accent, 1.15) : "#3a3a3e"
    }
    HoverHandler { cursorShape: Qt.PointingHandCursor }
    Shortcut {
        sequences: [control.mnemonic, "Alt+" + control.mnemonic]
        enabled: control.visible && control.mnemonic !== ""
        context: Qt.ApplicationShortcut
        // Q both asks to quit and answers Quit: holding it must not do both.
        autoRepeat: false
        onActivated: control.clicked()
    }
}
