# Files and sync

The iPhone and Mac apps read and write the files themselves. Neither needs the other.

## Files

Daypad's iCloud Drive folder is the root:

```text
~/Library/Mobile Documents/iCloud~com~waxmard~daypad/Documents/
```

| File | What |
|---|---|
| `<YYYY>/<MM>-<month>/sprintpad.md` | One file per month, for example `2026/12-december/sprintpad.md`. Each day is a `# <Mon> <d>` block, newest first. The newest month file is the live pad. |
| `bench.md` | Tasks set aside, grouped under their section's heading. |
| `lists.md` | Plain bullet lists, one `##` section each. |
| `prefs.json` | App settings, including the section order and sort choice. |
| `edits/<device id>.json` | Section edit times. Each app, widget and `pad` writes only its own file and reads them all, so Last Edited matches on every device. |

The folder is hidden in Finder and the Files app. Edit in the apps, and use `pad` in scripts. Do not edit the files directly. Daypad turns any plain line it finds in today's tasks, the bench or a list into a task or list item.

## Days, months and conflicts

- **New day:** the first app to open that day, on either device, starts it. So does any `pad` edit; `pad list` shows the new day but writes nothing. Open tasks carry into a new `# <Mon> <d>` block above the old one, which keeps its ticks. A Mac app left open starts the day at midnight. Tasks ticked before then stay recorded under yesterday.
- **New month:** the first open or `pad` edit in a new month moves today's block into that month's file and leaves the older days in the old file.
- **First launch:** the app shows "Checking iCloud…" until iCloud has listed its files. With no pad, it then shows "No pad yet" and creates one only when you tap "Start today's pad".
- **Conflicts:** when two devices edit a file offline, iCloud keeps both versions. The app merges them line by line without dropping a task: a task done in either version stays done, and tasks that exist in only one version are added. A task one device deleted, renamed, moved or benched can come back or appear twice.
- **Edits on the Mac:** edits save on their own. If the file changed underneath so an edit cannot be placed, the app saves nothing and shows an error.

## Install the iPhone app

1. Find the phone's udid with `xcrun devicectl list devices`.
2. Build and install the app on it:

   ```zsh
   cd ios && make install DEVICE=<udid> TEAM=<Apple team ID>
   ```

   To skip the arguments, set `DEVICE` and `TEAM` in `ios/local.mk`, which git ignores.

3. On the phone, add the **Daypad** widget (small, medium, or large) to the Home Screen. Optionally, add the **Add Daypad Task** control.

## Limits

- **iCloud lag:** an edit on one device reaches the other when iCloud delivers it, usually within a minute.
- **Widget:** the widget shows today's date and carried tasks before the app opens, but writes nothing until the app does.
- **Two month files:** two devices that both start a new month can each create its file. iCloud may keep one as `sprintpad 2.md`; the app merges it into `sprintpad.md` and deletes it.

## Troubleshooting

- **On the Mac, a file reads as old or empty:** open Daypad while online and wait for iCloud to finish.
