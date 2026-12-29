# Changelog

## 1.2.0

To keep your lists, put the new version in the same folder as the old one before you open it.

### Added
- **Edit blacklist** opens a simple editor for the games that are never validated. You can add any AppID, including games you haven't installed.

### Fixed
- The starting blacklist now has the right AppID for Far Cry 2, 19900 instead of 1990. If you already have a list, change it there yourself with **Edit blacklist**.

### Changed
- Your blacklist and list of validated games are now kept in `%AppData%\BulkSteamValidator`, instead of next to the app. Existing lists are copied there for you.
- The app and the command line now share the same lists. Each Windows account has its own.
- Updating no longer risks replacing your blacklist, because the download doesn't include one.
- If you use git and changed `validationBlacklist.txt`, git reports a conflict when you update. Keep your file, and it's copied like any other.

## 1.1.1

If you use the command line, keep your own `validationBlacklist.txt` when you update. The zip has its own copy.

### Fixed
- Maximising the window by double-clicking its title bar no longer ticks or unticks a game.
- The window now fits small or scaled screens, so its title bar can't open out of reach.
- Double-clicking **Validate** no longer stops the run straight away, and double-clicking **Stop** no longer starts a new one.
- Games that Steam refuses to validate, such as Warframe, are now skipped with the right reason. Before, they failed on every run.
- If Steam is still updating a game, its turn now waits for the update to finish.
- If Steam doesn't start three games in a row, the message now names them, so you can blacklist them.
- The clock going back, for example when daylight saving ends, no longer makes a run wait an extra hour.
- The app and the command line no longer interrupt each other. The second one tells you the first is still running.
- The command line returns exit code 2 if it couldn't save a result.
- `-Reset` keeps your history if Steam isn't signed in, instead of clearing it and then stopping.

### Security
- The app no longer loads most Windows components from its own folder, where someone else could have put a fake one. Keep it out of your Downloads folder too, as the README now explains.
- A line break in a game's name can no longer add an extra AppID to your lists.
- The README now says what to remove from Steam's log before posting it in a bug report.
- The release build now uses a fixed version of GitHub's checkout action.

## 1.1.0

If you used 1.0.0, validate every game once more: tick them all in the app, or use `-Reset` on the command line. The old version could record games that were never fully validated.

### Added
- An app, in a single exe. Use it to choose games, watch progress and manage the blacklist.
- Steam's folder is found automatically.
- Steam is started if it isn't running.
- `-Reset` to validate everything again, `-TimeoutMinutes`, and `-WhatIf` to preview.
- Notes in the blacklist, after a `#`.
- A message when Steam also installed an update while validating.
- Progress count, a summary at the end, and exit codes.
- This changelog.

### Fixed
- Games are only recorded as validated once Steam confirms it. Before, they were recorded as soon as validation started, so a game you interrupted was skipped from then on.
- The script now waits for the result in Steam's log. Before, it guessed from Steam's CPU use, so it could move on too early or wait the full 30 minutes for nothing.
- Large games are no longer cut off after 30 minutes while they're still being checked.
- Blacklisted games are no longer validated when their line has a space after the AppID.
- Libraries with accents or square brackets in their path are no longer missed.
- Empty or damaged game manifests are skipped with a warning.
- Games that aren't fully installed are skipped.
- A disconnected library drive is skipped with a clear warning.
- The script no longer asks for the Steam folder forever when nobody is there to answer.

### Changed
- The command-line script now needs the `src` folder next to it, so download the whole source code zip.
- Skipped games no longer pause the script for a second each.

## 1.0.0

- Initial release.
