# Tasks

- [x] 1. Move the start handling out of `Main.qml` into `NodeControl.qml`, with
  no change in behaviour. `tst_node_control.qml`.
- [x] 2. Add stop and restart to `NodeControl`, with both refusals and the held
  stop. `tst_node_control.qml`.
- [x] 3. Route the restart from the Embedded panel, with its passphrase, and
  keep the automatic start off a held or foreign-mode node.
  `tst_embedded_panel.qml`, `tst_setup_host.qml`.
- [x] 4. Add Settings › Node. `tst_node_section.qml`, which runs the shipping
  control, section and list together against a node that keeps state.
- [x] 5. Stop, start and restart a real node from the real app, with an
  unencrypted and an encrypted key.
