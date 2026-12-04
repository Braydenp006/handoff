# Task: replace the hex colours in styles.css with design tokens

Category: ui

Scope: styles.css

Read only: styles.css, tokens.css

Do not touch: tokens.css, anything else.

`tokens.css` defines the palette as custom properties on `:root`, one
`--color-<name>` per colour. `styles.css` ignores them and writes the same
eight hex values inline, sometimes twice and in mixed case.

Replace every hex colour literal in `styles.css` with the matching
`var(--color-…)` from `tokens.css`. Keep every rule, property and selector
where it is, and keep the casing of properties as it is; only the colour
values change.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
