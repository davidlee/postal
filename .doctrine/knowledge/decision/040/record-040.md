# DEC-040: tail subscribes on the human socket; a reader that falls behind is disconnected

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->


**Extended by DEC-063 (SL-008, reconciled at RV-050 F-10).** Not superseded. The tail events also include nine rally events:
`rally-opened`, `rally-refused`, `turn-passed`, `rally-nudged`, `rally-paused`, `rally-stalled`, `rally-resumed`, `referee-faulted`
and `rally-ended`. Turn notices and rally notices appear as message events named by their kind. The filters stay in the CLI, as this
decision chose. Intermediate rally states are live-only, like intermediate wake statuses.
