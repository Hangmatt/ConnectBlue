# Headcon

Connect paired Bluetooth headphones or speakers and switch your Mac’s audio output from a desktop widget, Terminal, or Apple Shortcuts. The widget and command-line tool keep separate device preferences.

## Build and run

Pair your device in **System Settings → Bluetooth**. Open `headcon.xcodeproj` in Xcode and choose a shared scheme.

| Scheme | Minimum macOS | What to do |
| --- | --- | --- |
| HeadconApp | 26.3 | Press ⌘R to open the setup app and register the bundled widget. |
| headcon | 26.0 | Build the CLI. The default Debug build leaves system links alone. |
| Headcon Release | 26.3 | Press ⌘B to build the app, widget, CLI, and debug symbols in `Release/` beside the project. |

The **Headcon Release** scheme bundles the widget inside `Headcon.app`. You can run `./Release/headcon --help` from the repository root without installing the CLI.

## Install or uninstall Headcon

Quit Headcon, then run `./install.sh` from the repository root. Choose **1** to install from the prebuilt files in `Release/`, **2** to uninstall, or **Q** to quit. Uninstalling works without `Release/` and keeps your settings and logs.

Setup asks for confirmation and administrator access. It installs or removes the app and bundled widget at `/Applications/Headcon.app`, the CLI at `/usr/local/bin/headcon`, and the manual at `/usr/local/share/man/man1/headcon.1`. Installation replaces existing copies and CLI or manual symlinks. To skip the menu and confirmation, run `./install.sh install --yes` or `./install.sh uninstall --yes`. The shortcut `./install.sh --yes` still installs Headcon.

## Set up the desktop widget

1. Open Headcon, click **Check Bluetooth Access**, and allow access when prompted.
2. Control-click the desktop, choose **Edit Widgets**, and add Headcon.
3. Control-click the widget, choose **Edit Widget**, and select a paired device. Add another widget for each additional device.
4. Click the widget to connect or disconnect. Each click checks the current connection. Changes made elsewhere appear on the next WidgetKit refresh.

Both audio options default to on. **Switch Audio Output** selects the device after connecting. Turn it off to let macOS handle routing. **Restore Previous Output** switches back to the remembered non-Bluetooth output if the selected device is still the active output when disconnected.

## Link the CLI and manual for development

Select the **headcon** scheme, open **Product → Scheme → Edit Scheme → Run → Info**, set **Build Configuration** to **Release**, and build with ⌘B. Only this scheme runs the [installer](scripts/install-release.sh) after a Release build. It may ask for administrator access.

| Installed link | Target in this checkout |
| --- | --- |
| `/usr/local/bin/headcon` | `Release/headcon` |
| `/usr/local/share/man/man1/headcon.1` | `Release/headcon.1` |

The installer updates existing symlinks and stops if a regular file occupies either destination. Moving the checkout or deleting `Release/` breaks the links. Rebuild with the **headcon** scheme in Release to recreate them. The **Headcon Release** scheme leaves the links unchanged but can update the executable they point to.

## Use the CLI

Run `headcon` in Terminal to choose a paired audio device by number, or enter `q` to cancel. Outside Terminal, Headcon shows a graphical picker when a choice is needed.

```sh
headcon -w             # Choose, connect, and remember a device
headcon --stored       # Check saved settings
headcon --show         # Show connected devices and the default output
headcon --disconnect   # Disconnect the current Bluetooth output
headcon --quiet        # Reconnect the saved device without prompting
```

To skip the picker, use a unique paired name or an address. If the CoreAudio output name differs, specify it with `-o`.

```sh
headcon -d "Studio Headphones"
headcon -m 01:23:45:67:89:AB -o "Studio Audio" -w
```

Disconnect targets the current Bluetooth output, which may differ from the saved device. Add `-d` or `-m` to require a match. Headcon remembers the last non-Bluetooth output even without `-w` and tries to restore it on disconnect. If unavailable, it keeps or selects another non-Bluetooth output when possible.

Run `headcon --help` or `man headcon` for the [full command reference](man/headcon.1).

## Apple Shortcuts

Install the CLI and run `headcon -w` once. In Shortcuts, create a **Run Shell Script** action using **zsh** for each shortcut. The [Shortcuts folder](Shortcuts/) contains both commands.

| Shortcut | Shell command |
| --- | --- |
| Headcon Connect | `/usr/local/bin/headcon --quiet` |
| Headcon Disconnect | `/usr/local/bin/headcon --quiet --disconnect` |

Allow scripts and Bluetooth access if prompted. Quiet mode suppresses the picker, progress messages, and status overlay. Errors go to standard error and return a nonzero exit status.

## Troubleshooting

- **No devices appear.** Check pairing and **System Settings → Privacy & Security → Bluetooth** for the app running the command.
- **The wrong device connects.** Check `headcon --stored` and save the correct address with `headcon -m 01:23:45:67:89:AB -w`, substituting your device’s address.
- **Bluetooth connects but audio stays on the Mac.** Check the output name in **System Settings → Sound → Output** and retry with `-o`. After the connection request returns, the CLI waits up to 20 seconds for Bluetooth and another 10 seconds for the output to appear.
- **The command fails.** Review `~/Library/Logs/headcon.log`. CLI preferences live in `~/Library/Application Support/headcon/settings.plist`.
