pragma ComponentBehavior: Bound
// The Liquid look (VDL2): per screen, the frame and its four zones.
import QtQuick
import Quickshell

Variants {
    model: Quickshell.screens

    Scope {
        id: scope

        required property ShellScreen modelData

        Zones {
            screen: scope.modelData
        }

        FrameWindow {
            screen: scope.modelData
        }
    }
}
