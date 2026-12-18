**Run.** `timeout -s KILL 5 zmx list | cat -A` inside session `postal.3`, zmx 1.0.2, 2026-12-18.

```
  name=postal.2^Ipid=1707857^Iclients=0^Icreated=1797296380^Icwd=file://…^Icmd=hcom-run claude^Iid=2^Iproject=postal^Istate=blocked$
M-bM-^FM-^R name=postal.3^Ipid=69168^Iclients=1^Icreated=1797563427^Icwd=file://…^Icmd=hcom-run claude^Iid=3^Iproject=postal^Istate=working$
```

`M-bM-^FM-^R ` is `→ ` in UTF-8. Fields after `created` vary by session (labels, `state`), and the pattern ignores them.

**Closes** the open item in SL-003 notes ("The line format of `zmx list` … Check it before IMP-001"). Found in SL-004 research.
