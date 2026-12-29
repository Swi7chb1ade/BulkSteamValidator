<div align="center">

# 🎮 Bulk Steam Validator

**Check the files of all your installed Steam games, one after another, in one go.**

[![Release](https://img.shields.io/github/v/release/Swi7chb1ade/BulkSteamValidator?style=for-the-badge&display_name=tag&label=release&color=2ea44f)](https://github.com/Swi7chb1ade/BulkSteamValidator/releases/latest)
![PowerShell](https://img.shields.io/badge/PowerShell-5.1_|_7+-5391FE?style=for-the-badge)
![Windows](https://img.shields.io/badge/Windows-10_|_11-0078D4?style=for-the-badge)
![Steam](https://img.shields.io/badge/Steam-client-1b2838?style=for-the-badge&logo=steam&logoColor=white)
[![License](https://img.shields.io/badge/license-Unlicense-blue?style=for-the-badge)](LICENSE)

[Features](#-features) • [Installation](#-installation) • [Usage](#-usage) • [Command line](#%EF%B8%8F-command-line) • [Blacklist](#-blacklist) • [Limitations](#-limitations) • [Building](#-building-and-releasing)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/app-dark.png">
  <img src="docs/app-light.png" width="560" alt="The app part way through validating a list of example games, showing the result for each one">
</picture>

</div>

---

## ✨ Features

| | Feature | What it does |
|:---:|---|---|
| 🪟 | **Simple app** | One small file, with nothing to install. Tick the games you want and press one button. Follows your Windows light or dark mode. |
| 🔍 | **Finds your games** | Finds Steam, all your library folders and every installed game. |
| ✅ | **Validates one at a time** | Runs Steam's own "Verify integrity of game files" on each game, and waits for it to finish before starting the next. |
| 📋 | **Reads Steam's log** | Uses the result Steam logs for each game, including how many files didn't match and were replaced. |
| ⏯️ | **Stop and carry on** | Remembers the games Steam has confirmed. Stop at any time, and the next run picks up where you left off. |
| 🚫 | **Blacklist** | Never validates the games you choose. |
| 🩹 | **Keeps going** | Moves on if a game fails or gets stuck, and tells you why. |
| ⌨️ | **Command line too** | Includes a command-line version for scripts and scheduled tasks. |

---

## 📦 Installation

**You'll need**

- Windows 10 or later
- Steam, signed in to your account

**Then**

1. Download [**BulkSteamValidator.exe**](https://github.com/Swi7chb1ade/BulkSteamValidator/releases/latest/download/BulkSteamValidator.exe) from the latest release.
2. Put it in a folder of its own that you can write to, such as one in your Documents. The app keeps its lists next to it.

> [!IMPORTANT]
> Don't run the app from your Downloads folder. Windows can load other files that sit next to a program, so keep it in a folder that only has files you trust.

There's nothing to install. The app uses the PowerShell that comes with Windows.

> [!NOTE]
> The app isn't signed, so Windows may warn you the first time. Select **More info**, then **Run anyway**.

---

## 🚀 Usage

> [!IMPORTANT]
> Validating puts back a game's original files, so it can undo mods. It also installs any update the game is waiting for. Add games you want left alone to the [blacklist](#-blacklist) first.

1. Open `BulkSteamValidator.exe`.
2. Tick the games to validate. Games you haven't validated yet are already ticked.
3. Select **Validate**.

If Steam isn't running, the app starts it and waits up to 5 minutes for you to be signed in.

You can stop at any time. Games already validated are remembered, and the one being checked at that point is validated again next time.

> [!TIP]
> To check a game again, tick it. Use the box above the list to tick them all.

---

## ⌨️ Command line

The command-line version is a script, separate from the app:

1. Download the [**source code**](https://github.com/Swi7chb1ade/BulkSteamValidator/archive/refs/heads/main.zip).
2. Windows blocks downloaded scripts, so unblock the zip before you extract it: right-click it, choose **Properties**, tick **Unblock**, then select **OK**.
3. Extract the zip and keep its files together. If you're updating, keep your own `validationBlacklist.txt` instead of letting the zip replace it.
4. Open PowerShell in that folder and run:

   ```powershell
   powershell -ExecutionPolicy RemoteSigned -File .\BulkSteamValidator.ps1
   ```

This validates every game that isn't blacklisted or already validated. Press Ctrl+C to stop. It works in Windows PowerShell 5.1 and PowerShell 7+.

| Option | What it does |
|---|---|
| `-SteamDir "D:\Steam"` | Sets the folder that `steam.exe` is in. You only need this if Steam isn't found automatically. |
| `-TimeoutMinutes 60` | Sets how long a game can go without progress before the script moves on. The default is 30, and the most is 360. |
| `-Reset` | Forgets which games were already validated and starts again. |
| `-WhatIf` | Lists the games that would be validated, without validating them. |

<details>
<summary><b>Exit codes for scripts</b></summary>

<br>

| Code | Meaning |
|:---:|---|
| `0` | Finished, and nothing failed. Games that Steam refuses to validate don't count. |
| `1` | The script couldn't start, or stopped early |
| `2` | Finished, but some games need another try; they're listed in the output |

</details>

---

## 🚫 Blacklist

In the app, select the 🚫 button next to a game to never validate it. Select it again to allow it.

You can also edit `validationBlacklist.txt` yourself. Add a game's AppID, one per line. Anything after a `#` is a note for yourself:

```text
220240 # Far Cry 3
489830 # Skyrim Special Edition, modded
```

The AppID is the number in the game's Steam store address: `store.steampowered.com/app/220240`.

A few games are already listed. Remove any you do want to validate.

> [!TIP]
> To update the app, replace the exe and keep the two lists next to it. For the command line, see the note in [step 3](#%EF%B8%8F-command-line).

### 📂 Files

Both are kept in the same folder as the app, and it creates them for you.

| File | What it's for |
|---|---|
| `validationBlacklist.txt` | Games that are never validated |
| `validatedIDs.txt` | Games already validated |

---

## 📌 Limitations

- **Steam changes page as it goes.** Steam opens each game's library page when it starts validating it, so it's best to run this when you're not using the PC.
- **Desktop mode only.** Validation probably won't start while Steam is in Big Picture mode.
- **Running games are skipped.** Close your games first. Any that are skipped are tried again next time.
- **Some games can't be validated.** Steam refuses to check a few games that update themselves, such as Warframe. They're skipped, and you can blacklist them.
- **One run at a time.** The app and the command line can't validate at the same time.
- **Large libraries take hours.** Every file is read from disk, and damaged files are downloaded again. A game that isn't finished after 6 hours is left for next time.
- **A few mismatches are normal.** Some games change their own files, so Steam may replace the same ones each time.
- **It depends on Steam's log.** If a Steam update changes the log's wording, games may be reported as not validated, or the number of replaced files may be missing.

---

## 🔧 Building and releasing

The build uses the C# compiler that comes with Windows, so there's nothing to install.

```powershell
git clone https://github.com/Swi7chb1ade/BulkSteamValidator.git
cd BulkSteamValidator
powershell -ExecutionPolicy Bypass -File .\scripts\Build-Release.ps1
```

This creates `publish\BulkSteamValidator.exe`.

<details>
<summary><b>Publishing a release</b></summary>

<br>

1. Set `$appVersion` in `src\Gui.ps1`, and `Version` at the top of `BulkSteamValidator.ps1`.
2. Add a matching section to [CHANGELOG.md](CHANGELOG.md).
3. Commit and push to `main`, then push a tag with the same version:

   ```powershell
   git tag v1.2.3
   git push origin v1.2.3
   ```

GitHub Actions builds the exe and publishes the release with those notes. It stops if the tag, versions and changelog don't match.

</details>

---

## 🐛 Reporting a bug

Please [open an issue](https://github.com/Swi7chb1ade/BulkSteamValidator/issues) and include:

- what you expected and what happened
- a screenshot of the app, or the command line's output
- the lines for that game from `logs\content_log.txt` in your Steam folder

Issues are public, so check the log lines first. Remove anything like `[U:1:123456]`, which is a Steam account ID, and any folder that shows your name.

---

## 🤖 AI disclaimer

This app's code and documentation were written with the help of AI (Anthropic's Claude), directed by a human. It may contain mistakes, so please [report anything that looks wrong](https://github.com/Swi7chb1ade/BulkSteamValidator/issues). All of the code is here for you to read before you run it.

---

## 📜 License

**Free for anyone to use, change, share or sell.**

Released into the public domain under the [Unlicense](LICENSE).

---

<div align="center">

*Bulk Steam Validator is not affiliated with or endorsed by Valve.*

</div>
