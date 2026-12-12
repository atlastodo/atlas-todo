## v0.2.0-rc.11

### Features
- Quick add highlights the priority and repeat words too
- An archived project can be deleted from the Projects screen
- Show completed in a list's view menu adds a Completed group
- Screen readers hear toasts, sync trouble and the end of a focus phase

### Fixes
- Adding a task in a project keeps the field open for the next
- With reduce motion on, a toast stays its full time
- On the web, the page's language follows the app's
- On the web, the data and sync state live in IndexedDB, not the 5 MB of localStorage
- One copy of the app runs at a time, so two never save over each other

### Documentation
- The Linux upgrade path with Nix, sync's spec status, what Stats' charts expose

### Maintenance
- 3 maintenance commits (CI, build, tests) ([full list](https://github.com/atlastodo/atlas-todo/compare/v0.2.0-rc.10...v0.2.0-rc.11))
