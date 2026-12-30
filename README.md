# daypad

Daypad keeps your tasks in plain markdown files you own. The iPhone app and widget and the Mac app read and edit them in an iCloud Drive folder. On the Mac, the `pad` command also reads and edits today's block. All of it is Swift, in `ios/`.

```text
iPhone (app, widget) ◀──▶ iCloud Drive folder ◀──▶ Mac app, pad, nvim, Obsidian
```

## Run

```bash
make mac                            # build, install and open Daypad.app, and install pad
pad list                            # today's tasks as JSON
pad add "buy milk #Errands"
pad tick Errands "buy milk"         # also untick and rm
make test                           # unit tests in the iPhone simulator
```

`make mac` needs Xcode, [xcodegen](https://github.com/yonaskolb/XcodeGen) and `TEAM=<Apple team ID>` in `ios/local.mk`. It installs the app in `/Applications` and `pad` in `~/.local/bin`. In the app, press ⌘? to see every shortcut.

`pad` uses the newest month file under `~/sprintpads`. After you open Daypad once, link that path to the iCloud folder:

```bash
ln -s "$HOME/Library/Mobile Documents/iCloud~com~waxmard~daypad/Documents" ~/sprintpads
```

Or use `pad --root DIR` for another folder.

### Sign your own build

The app and iCloud IDs belong to the owner's Apple team. To build for your own iPhone or Mac, you need a paid Apple Developer account, because Daypad uses iCloud. Replace the ID prefix with your own before you run `make mac`:

```bash
git grep -l 'com\.waxmard' -- ios | xargs sed -i '' 's/com\.waxmard/com.example/g'
```

Use the same prefix in the `~/sprintpads` link above. The simulator tests need no Apple account.

The test command for agent shells and the repo rules: [AGENTS.md](AGENTS.md).

How the files are laid out and how devices stay in step: [docs/sync.md](docs/sync.md).

## Automate

Links open a page in the iPhone and Mac apps. Percent-encode the section or list name.

```bash
open "daypad://section/Errands"     # also daypad://tasks, daypad://done and daypad://add
```

On the Mac, a script can read the page that is open:

```bash
defaults read com.waxmard.daypad tab           # next (the Tasks page), sections or done
defaults read com.waxmard.daypad openSection   # the section or list, when tab is sections
```
