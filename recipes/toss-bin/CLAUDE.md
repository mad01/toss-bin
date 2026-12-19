# CLAUDE.md: toss-bin recipe

The ralph recipe for toss-bin. Machines consume it from a ralph recipe source
named `toss-bin` (this repo, cached at `~/.config/ralph/sources/toss-bin`), so
its identity is `toss-bin/toss-bin`. It builds the binary from that cache,
installs it to `~/.local/bin/toss-bin`, and defines the `rm` shell function
that routes deletes through `toss-bin --safe-mode`, falling back to plain `rm`
when the binary is missing.

Do not rename the item keys `packages.toss_bin` and `shell.functions.rm`
(the `rm_alias` default): ralph state is keyed on them, and item keys are
global across recipe sources.

The wrapper's name is the recipe variable `rm_alias` (default `rm`). A
machine overrides it without touching the recipe:

```toml
[recipes_config.overrides."toss-bin/toss-bin"]
vars = { rm_alias = "del" }
```

Recipe variables need ralph cd7a913 or newer; an older ralph rejects the
`{{vars.rm_alias}}` function name at validation and the whole `ralph up`
fails.

The only machine-private piece is optional: a machine that wants extra
protected paths ships `~/.config/toss-bin/config.yaml` from the consuming
repo; without it the built-in deny-list applies. There is no MCP
registration and no service.
