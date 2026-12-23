# EVD-044: First real use of rallies: SL-051's adversarial design in orrery, 2026-12-23

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->

**What.** Postal rallies' first use outside testing: the adversarial design
of orrery's SL-051 (containment). Designer orrery.82 (Claude Code, Opus) and
critic orrery.81 (Codex, GPT-6.2-Sol); the human set the seats up and
watched. A third session (Claude) checked both panes through zmx every 15
minutes (IDE-001's role).

| rally | referee | passes | ended |
|---|---|---|---|
| 4477772c | none | 18 | closed by the designer for a handover the human asked for |
| 67919c5c | none | 8 | closed by the designer |
| f4412f8a | `doctrine-rv`, orrery RV-289 | 4 | `over`, by the referee |

**Worked.**

- 30 turn passes, none lost.
- Wake latency: Claude about 1 s after the peer's send; Codex 4 to 5 s.
- Handover across conversations: the designer closed the rally with a
  handover note. A fresh conversation on the same launch opened a new
  rally, and the critic's last message (sent 37 s before the close) was
  carried into the slice's notes.
- The referee kept the turn on the RV-289 ledger. A stop refusal kept the
  responder working while findings still waited for it.
- DEC-058's refusal budget behaved as documented.

**Did not work.**

1. A rally ended by its referee (`over`) sent both end notices with
   `wake=null`. The responder still had work (conclude, bring the
   acceptance brief to the human) and sat idle for 17 minutes, until the
   human typed. Evidence for ISS-010.
2. A holder waiting for the human paid 3 refusals and a nudge wake on a
   145k context. IMP-010.
3. A turn-notice beside every passing message, each needing an ack: 21 and
   17 `postal_ack` calls. IMP-011.
4. Context: the designer was woken at 88k to 269k. The human forced a
   handover at about 280k, where quality declines and cost grows. Postal
   did not cause this, but long rallies make it likely. RSK-004, IMP-006,
   IDE-001.

**Where the raw material is.** orrery's
`.doctrine/state/sl-051-rally/` (gitignored, on the human's machine):
`notes.md`, `broker.log` (journalctl from 20:30 local), and the extracted
designer and critic timelines. Times there are UTC (local is UTC+11).
