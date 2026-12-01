// One role of the Liquid type scale (Vogix/Type): a size as a ratio of the
// type root, and a weight on Qt 6's scale.
import QtQuick

QtObject {
    required property real size
    required property int weight
    // "words" or "numbers" (lib/type.js Families).
    required property string family
}
