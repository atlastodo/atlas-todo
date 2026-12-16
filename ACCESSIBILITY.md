# Accessibility

Atlas Todo should be usable with a keyboard, a screen reader, larger text and reduced motion. The
target is [WCAG 2.2](https://www.w3.org/TR/WCAG22/) level AA on every platform the project ships:
the web app, Android and the Linux desktop app.

Nobody has audited the app yet. What is below is what the code does and what is known to be
missing.

## What the app does

- **Names and roles:** every icon-only button is announced as a button with its tooltip as its
  name, and dimmed when it does nothing; so are the other tapped controls (sidebar items, which
  say which view is shown, calendar days, colour swatches named by colour), and a task's checkbox
  and a habit's check say whether they are done (spec N-22). Fields, switches and menus are
  Flutter's own, with their standard roles.
- **Keyboard (web and desktop):** Tab reaches every button and field, Enter or Space presses a
  button, and the focused one shows its highlight. Lists move with `j` and `k`, Enter opens and
  Escape closes. Ctrl/Cmd+K opens search and the command palette, and `?` lists every shortcut.
- **Contrast:** text, secondary text, links and status colours are at least 4.5:1 against their
  backgrounds in light and dark mode, and so is white on every accent colour; a test checks them.
- **Text size:** text follows the system's font size; every screen is checked at 130% and 200%
  on a phone and at 200% on a desktop, and in the longer languages, for anything cut off or
  overflowing (spec OB-4, `smoke_test`).
- **Announcements:** a screen reader says each toast, the sync status when it runs into trouble
  and when it recovers, and the end of a focus phase (spec N-27). On the web the page's
  language follows the app's, so it is read with the right pronunciation.
- **Reduced motion:** with the system setting on, animations are cut short on Android and the
  Linux desktop, and a toast still stays its full time (spec N-26).

## Known gaps

- On the web, animations play even with the browser's reduce-motion setting on: Flutter's web
  engine doesn't read it. On Android and the Linux desktop they are cut short.
- Reordering tasks and habits needs dragging; only sections have "Move up" and "Move down" in
  their menu.
- Single-key shortcuts (such as `j`, `k`, `a`, `c`, `t`) can't be turned off or remapped, which
  gets in the way of speech input (WCAG 2.1.4).
- Each bar in Stats has a tooltip with its value, which screen readers read, but there is no
  table view, and a habit's strength curve has no values at all.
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
