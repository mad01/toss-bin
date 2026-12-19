# Security

toss-bin is a safe `rm` replacement for one macOS machine. It runs on the
machine that installed it and only moves the paths it is given into
`~/.Trash/my-trash/`. A bug that lets it move, change or delete more than its
docs say still counts as a security issue. That covers a path safe mode
should block, a path outside the temp roots under `--temp-only`, and a move
that lands outside the trash. So does anything that sends local data off the
machine.

## Reporting a vulnerability

Use GitHub's private vulnerability reporting: open the Security tab of this
repository and choose "Report a vulnerability". That keeps the details out of
the public issue list until a fix has shipped.

Include the output of `toss-bin --version` and steps to reproduce.

## What to expect

This is a one-person project. Reports get an acknowledgement within a week.
Fixes ship as a normal release, with a line in the CHANGELOG.

## Supported versions

Only the latest release gets fixes. Releases are tagged `vX.Y.Z`.
