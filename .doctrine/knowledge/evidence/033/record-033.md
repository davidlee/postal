# EVD-033: pi installs a git package with npm install --omit=dev, so postal's devDependencies install nothing

<!-- Knowledge record body — context, detail, links. The structured, queried
     fields live in the sister `record-NNN.toml`; this prose is free-form and is
     never structurally parsed (the storage rule). -->

**Inspection.** The pi 1.10.0 binary (`/nix/store/…-pi-1.10.0/libexec/pi/pi`, a Bun executable) embeds its package manager. `strings` shows:

```
installGit(source, scope) { … git clone source.repo targetDir; git checkout source.ref;
  if (existsSync(join(targetDir, "package.json"))) runNpmCommand(getGitDependencyInstallArgs(), { cwd: targetDir }) … }
getGitDependencyInstallArgs() { … case "npm": return ["install", "--omit=dev", "--legacy-peer-deps", "--no-audit", "--no-fund"]; … }
```

No home sets `npmCommand`, so npm is used.

**Run.** `git clone ~/dev/postal <tmp>; npm install --omit=dev --legacy-peer-deps --no-audit --no-fund` → `up to date in 190ms`, exit 0, no `node_modules`.

**Closes** the assumption in SL-004 design §5 ("pi installs a git package without trouble from postal's `devDependencies`"). Still unobserved: the real pin from GitHub in a fresh home, which needs postal pushed; SL-004's home-install phase and VH 3 observe it.
