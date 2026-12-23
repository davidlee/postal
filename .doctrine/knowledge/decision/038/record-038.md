# DEC-038: The human and admin sockets speak the launch protocol, owned by human and admin

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->


**Extended by DEC-063 (SL-008, reconciled at RV-050 F-10).** Not superseded. The launch socket also accepts `rally-open`,
`rally-close`, `rally-show`, and the hook requests `stop-check` and `report-interrupt`. The human socket also accepts `rally-stop` and
`rally-show`. The admin socket gains nothing.
