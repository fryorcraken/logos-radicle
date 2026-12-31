#!/usr/bin/env sh
# Two QML mistakes that qmllint does not report.
#
# Run from the repository root: `sh .github/scripts/check-qml-conventions.sh`.
set -eu

# A local Foo.qml whose name matches a QtQuick(.Controls) type is silently
# ignored: the built-in wins, and the failure surfaces much later as "Cannot
# assign to non-existent property".
reserved="TabBar SearchField Button Label TextField ComboBox ScrollView
          StackView Page Pane Frame Control Popup Menu Dialog Slider
          Switch CheckBox RadioButton ToolBar SpinBox Drawer Action
          Item Text Rectangle Image Row Column Grid Flow Repeater"

fail=0
for f in radicle-ui/src/qml/*.qml; do
  [ -f "$f" ] || { echo "no QML files found" >&2; exit 1; }
  n=$(basename "$f" .qml)
  for r in $reserved; do
    if [ "$n" = "$r" ]; then
      echo "::error file=$f::'$n' shadows the Qt built-in type of the same name, rename it"
      fail=1
    fi
  done
  if grep -qE '\b(ColumnLayout|RowLayout|GridLayout|StackLayout|Layout\.)' "$f" \
     && ! grep -q 'import QtQuick.Layouts' "$f"; then
    echo "::error file=$f::uses a Layout type without 'import QtQuick.Layouts'"
    fail=1
  fi
done
[ "$fail" -eq 0 ] || exit 1
echo "ok: no shadowed component names, layout imports present"
