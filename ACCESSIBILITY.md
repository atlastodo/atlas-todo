# Accessibility

Atlas Todo should be usable with a keyboard, a screen reader, larger text and reduced motion. The
target is [WCAG 2.2](https://www.w3.org/TR/WCAG22/) level AA on every platform the project ships:
the web app, Android and the Linux desktop app.

Nobody has audited the app yet. What is below is what the code does and what is known to be
missing.

## What the app does

- **Names and roles:** every icon-only button is announced as a button with its tooltip as its
  name, and dimmed when it does nothing (spec N-22). Fields, switches, checkboxes and menus are
  Flutter's own, with their standard roles.
- **Keyboard (web and desktop):** Tab reaches every button and field, Enter or Space presses a
  button, and the focused one shows its highlight. Lists move with `j` and `k`, Enter opens and
  Escape closes. Ctrl/Cmd+K opens search and the command palette, and `?` lists every shortcut.
- **Contrast:** text, secondary text, links and status colours are at least 4.5:1 against their
  backgrounds in light and dark mode, and so is white on every accent colour; a test checks them.
- **Text size:** text follows the system's font size.

## Known gaps

- With the system's reduce-motion setting on, animations still play.
- Toasts, the sync status and the focus timer are shown, not announced to screen readers.
- On the web, the page's language stays English whatever the UI language, so a screen reader
  reads Danish with English pronunciation.
- Reordering tasks and habits needs dragging; only sections have "Move up" and "Move down" in
  their menu.
- Single-key shortcuts (such as `j`, `k`, `a`, `c`, `t`) can't be turned off or remapped, which
  gets in the way of speech input (WCAG 2.1.4).
- Charts in Stats have no text or table equivalent.
- No one has tested the app end to end with TalkBack, NVDA or Orca yet. Reports from people who
  use them are especially welcome.

## Reporting a problem

Open an [accessibility issue](https://github.com/atlastodo/atlas-todo/issues/new?template=accessibility.yml).
Say what you tried to do, what happened, and which device, browser and assistive technology (and
versions) you use. Accessibility bugs that block a task are treated like any other bug that
blocks a task: they come first.

## For contributors

A UI change should keep the above true. Check it with the keyboard alone, give new controls a
name and role, don't use colour as the only signal, and keep text at 4.5:1. The
[pull request template](./.github/PULL_REQUEST_TEMPLATE.md) has the checklist item.
