<p align="center"><img src="docs/icon.png" width="96" alt=""></p>
<h1 align="center">LoL - Settings Transfer</h1>
<p align="center">Copy your League of Legends settings from one account to another, in four steps.<br>By Yumhira · <a href="README.fr.md">Lire en français</a></p>

![The four steps: account A, account B, choice, report](docs/screens-en.png)

## What it copies

- Hotkeys, quick cast included
- Mouse, minimap, camera and sound settings
- Interface and game settings
- Rune pages
- Item sets

You choose what to copy. The tool backs up account B first, checks every setting afterwards, and shows a report of what worked and what didn't. One click undoes the transfer.

## Download

1. Get `LoL - Settings Transfer.zip` from the [Releases page](../../releases) and extract it.
2. Run `LoL - Settings Transfer.exe`. You need Windows 10 (version 1803) or later.

The file isn't signed yet, so Windows may show a warning: click **More info**, then **Run anyway**.

When a new version is out, the tool tells you at startup and can update itself. You can turn this off on its Instructions page.

## How to use it

1. Open the LoL client and log in to **account A**, the one to copy.
2. Click **Yes, copy its settings**.
3. In the client, log out and log in to **account B**. Keep the tool open: it moves on by itself.
4. Turn off what you don't want, then click **Copy everything**.
5. Read the report, close the tool, and start your game.

Backups are in `Documents\LoL - Settings Transfer`. The tool speaks English, French, Spanish, German, Italian and Portuguese.

## What it can't copy

The LoL client doesn't give access to these settings, so you set them in the game:

- colorblind mode
- brightness, contrast and gamma
- minimap opacity
- camera mode, zoom and shake
- size and position of the chat and shop
- FPS display

## Good to know

- **No password.** You log in through the LoL client. The tool never asks for your login.
- **Your settings stay on your PC.** The tool talks to the LoL client on your own machine. At startup, it also asks GitHub for its latest version, without sending anything about you or your accounts. See [Privacy](#privacy).
- **It doesn't touch the game itself.** It reads and writes settings through the client's local API, and waits if you are in a game.
- **It is unofficial.** Riot Games hasn't reviewed or approved it, so use it at your own risk.
- **It is new.** Version 1.0 has copied hotkeys and game settings between real accounts. Rune pages have been copied too. Item sets have only been tested against a simulated LoL client so far. If something goes wrong, open an issue and paste the report.

## Build it yourself

You need Python 3, and MinGW-w64 for the `.exe`. Without it, you only get the `.cmd`: the same tool as one readable script, also used by the tests.

```
python3 build.py             # result in dist/
pwsh tests/engine.ps1        # transfer, undo and reports, against a fake LoL client
```

| Folder | Content |
| --- | --- |
| `src/engine.ps1` | Reads, writes and checks the settings through the client |
| `src/window.xaml`, `src/window.ps1` | The window |
| `src/display.ps1`, `src/texts.py` | Report and translations |
| `launcher/` | The small program that starts the script from the `.exe` |
| `tests/` | The fake LoL client and the tests |

Code comments are in French. To fix or add a translation, edit `src/texts.py`.

## Privacy

This tool has no account, no statistics and no server of its own. It makes two kinds of connections:

- to the LoL client, on your own PC, to read and write your settings;
- to GitHub, to look for a new version at startup, and to download it if you click **Update**. Like any website, GitHub sees your IP address ([its privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement)). To turn this off, open **Instructions** and untick **Tell me about new versions**.

## Code signing policy

Releases are not signed yet. The project plans to apply to the [SignPath Foundation](https://signpath.org) program for open source projects, and the release workflow is ready for it. This section will be updated if the project is accepted.

- Every release is built by [GitHub Actions](.github/workflows/build.yml) from the code in this repository, never on a personal computer.
- Author, reviewer and approver: [Yumhira](https://github.com/Yumhira). Each release is approved by hand.
- Privacy: see [above](#privacy).

GitHub also signs a proof that a release was built from this code. To check it: `gh attestation verify "LoL - Settings Transfer.exe" -R Yumhira/lol-settings-transfer`.

## License

The code is under the [MIT license](LICENSE). It doesn't cover the images from League of Legends, which belong to Riot Games.

---

LoL - Settings Transfer was created under Riot Games' ["Legal Jibber Jabber"](https://www.riotgames.com/en/legal) policy using assets owned by Riot Games. Riot Games does not endorse or sponsor this project.

LoL - Settings Transfer isn't endorsed by Riot Games and doesn't reflect the views or opinions of Riot Games or anyone officially involved in producing or managing Riot Games properties. Riot Games and all associated properties are trademarks or registered trademarks of Riot Games, Inc.
