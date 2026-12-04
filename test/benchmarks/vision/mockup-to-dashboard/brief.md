# Task: build the dashboard shown in the mockup

Category: vision

Scope: index.html, styles.css

Read only: mockup.png, index.html, styles.css

Do not touch: mockup.png.

`mockup.png` is the design. It is the only source for the copy, the numbers and
the colours; the skeleton files do not contain them.

Rewrite `index.html` and `styles.css` to match it:

- a header with the brand and three navigation links, in the order shown;
- an `h1`, then exactly three `<article class="stat">` cards, each containing a
  `<p class="stat-label">` and a `<p class="stat-value">`, in the order shown;
- a `<button class="export">Export CSV</button>` below the cards;
- a footer with the timestamp shown in the mockup;
- the page background, top bar, card surface, border, muted text, body text and
  export button must use the exact hex colours from the mockup, written as
  six-digit hex literals in `styles.css`;
- use a grid or flex layout for the cards; link `styles.css` from the page;
- do not reference or embed `mockup.png` in the page, and add no scripts or
  external assets.

Acceptance: `bash {{BENCH}}/check.sh`

Report: files changed, tests run, uncertainties.
