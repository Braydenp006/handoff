# Task: drive every colour from tokens, with a dark theme

Category: ui

Scope: tokens.css, styles.css, components.css, forms.css

Read only: tokens.css, styles.css, components.css, forms.css, index.html, settings.html

Do not touch: index.html, settings.html, anything else.

The workspace dashboard has two pages (`index.html`, `settings.html`) that share
four stylesheets. Every colour the pages paint is currently written as a hex or
`rgb()` literal somewhere in the stylesheets, and there is no dark theme.

Make the palette live in `tokens.css` only:

- Declare one `--color-…` custom property per colour on `:root`, and use
  `var(--color-…)` in the other stylesheets in place of every literal colour.
- Add a `:root[data-theme="dark"]` block that overrides **every** token with a
  darker value, adding no token that `:root` does not already define.
- After the change, no file except `tokens.css` may contain a hex colour or an
  `rgb()`/`rgba()`/`hsl()`/`hsla()` call, and every `var()` must name a token
  that `tokens.css` defines.
- Keep every selector, property and declaration where it is, and keep the two
  pages exactly as they are: their markup is not part of the change.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
