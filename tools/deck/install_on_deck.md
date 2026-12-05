# Installing the Steam Deck build (ticket 31)

The Deck build runs as a non-Steam game. Build it on the Mac, copy it over, add it to Steam, set
the controller layout, play in Gaming Mode.

## 1. Build on the Mac

1. Godot 4.7 export templates must be installed once (`tools/export.sh` stops and says so if not):
   open the Godot editor, Editor > Manage Export Templates > Download and Install.
2. In the repo: `tools/export.sh`. It runs `tools/check.sh` first (about 8 minutes), then writes
   `build/deck/` (the game `sloop32.x86_64`, `launch.sh`, this guide and the controller template)
   and `build/mac/Sloop 32.zip`. It ends with `EXPORT PASSED` and the file sizes.
   It writes the version (`0.1.<commits>`) into `data/version.txt` only for the export and puts the
   file back afterwards, so it leaves no tracked file changed and is safe to run in any checkout.
   `tools/export.sh --skip-checks` skips the `tools/check.sh` step and exports straight away (it
   prints a notice that checks were skipped); use it only when the checks already passed on this commit.

## 2. Enable SSH on the Deck (once)

1. Hold the power button, choose **Switch to Desktop**.
2. Open **Konsole** (Steam menu at the bottom left > System > Konsole).
3. If the `deck` user has no password yet, run `passwd` and set one.
4. Run `sudo systemctl enable --now sshd`.
5. Keep the Deck on the same Wi-Fi network as the Mac. Its name on the network is usually
   `steamdeck.local` (or find its IP address with `ip addr`).

## 3. Copy the build

From the Mac, in the repo:

```
ssh deck@steamdeck.local 'mkdir -p ~/Games/sloop32'
scp -r build/deck/* deck@steamdeck.local:~/Games/sloop32/
ssh deck@steamdeck.local 'chmod +x ~/Games/sloop32/launch.sh ~/Games/sloop32/sloop32.x86_64'
```

No network? Copy `build/deck/` to a USB stick, plug it into the Deck in Desktop Mode, and copy
the folder to `/home/deck/Games/sloop32/` with the Dolphin file manager. Then in Konsole run the
`chmod +x` line above without the `ssh ...` part.

## 4. Add it to Steam (Desktop Mode)

1. Open Steam (desktop shortcut).
2. Games > **Add a Non-Steam Game to My Library...** > **Browse...**
3. Set the file type filter to **All Files**, pick `/home/deck/Games/sloop32/launch.sh`, then
   **Add Selected Programs**.
4. In the library, right-click the new entry > **Properties**: rename it to **Sloop 32**. Leave
   the launch options empty.

## 5. Controller layout

The game expects a standard Xbox-style gamepad (input map from ticket 10). Pick one:

- **Template (simplest):** in the game's page, controller icon > **Controller settings** >
  current layout > **Browse configs** > **Templates** > **Gamepad**. Apply.
- **Import our file:** copy `steam_input_template.vdf` to
  `~/.local/share/Steam/controller_base/templates/sloop32_gamepad.vdf` (restart Steam), then pick
  it under Browse configs > Templates.

Either way: back grips unbound, gyro off.

## 6. Play

Return to Gaming Mode (desktop shortcut **Return to Gaming Mode**) and start **Sloop 32** from
the library (Non-Steam section).

## 7. What to check (then tell Claude "Deck checked on <date>")

- It launches from Gaming Mode and reaches the game.
- Sticks, triggers, bumpers, face buttons, D-pad, View and Menu all do what the HUD says.
- Press the power button to suspend, wake it: the game is paused and resumes when you unpause.
- With an external Bluetooth pad: switch it off; the game pauses and shows "Reconnect the
  controller".
