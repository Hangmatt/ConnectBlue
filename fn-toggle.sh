#!/bin/zsh
# fn-toggle.sh — toggle F1–F12 between media keys and standard function keys.
# No UI scripting, no System Settings, no logout/reboot. Tested: macOS 27.0 (26A428), M1 Pro.
# Usage: fn-toggle.sh [on|off|toggle]   (on = standard F1–F12, off = media keys; default = toggle)

# ── Config ────────────────────────────────────────────────────────────────
KEY="com.apple.keyboard.fnState"   # global pref System Settings writes (1 = standard F-keys)
ACTIVATE="/System/Library/PrivateFrameworks/SystemAdministration.framework/Resources/activateSettings"

# ── Read current state (missing key = 0 = media keys) ────────────────────
current=$(defaults read -g "$KEY" 2>/dev/null || echo 0)

# ── Decide target state from argument ────────────────────────────────────
case "${1:-toggle}" in
  on)  new=1 ;;
  off) new=0 ;;
  *)   new=$(( current == 1 ? 0 : 1 )) ;;
esac

# ── Persist preference (survives reboot; keeps System Settings in sync) ──
defaults write -g "$KEY" -bool $([[ $new == 1 ]] && echo true || echo false)

# ── Apply live, method 1: push value straight into the HID event system ──
hidutil property --set "{\"HIDFKeyMode\":$new}" >/dev/null 2>&1

# ── Apply live, method 2: re-read user prefs into HID drivers (fallback) ─
[[ -x "$ACTIVATE" ]] && "$ACTIVATE" -u >/dev/null 2>&1

# ── Feedback: temporary on-screen HUD (auto-hides, not kept in Notification Center) ──
if [[ $new == 1 ]]; then msg="F1–F12: standard function keys"; else msg="F1–F12: media keys"; fi
HUD_SECONDS=1.5
osascript -l JavaScript - "$msg" "$HUD_SECONDS" >/dev/null 2>&1 <<'JXA' &!
ObjC.import('Cocoa');
function run(argv) {
  const text = argv[0], secs = parseFloat(argv[1]);
  const app = $.NSApplication.sharedApplication;
  app.setActivationPolicy($.NSApplicationActivationPolicyAccessory);   // no Dock icon, no focus steal
  // Label: sized to text, white on dark rounded panel
  const label = $.NSTextField.labelWithString(text);
  label.font = $.NSFont.systemFontOfSizeWeight(18, 0.3);
  label.textColor = $.NSColor.whiteColor;
  label.sizeToFit;
  const w = label.frame.size.width + 48, h = 56;
  // Position: centred, lower third of main screen
  const sf = $.NSScreen.mainScreen.frame;
  const rect = $.NSMakeRect((sf.size.width - w) / 2, sf.size.height * 0.2, w, h);
  const win = $.NSPanel.alloc.initWithContentRectStyleMaskBackingDefer(rect, $.NSWindowStyleMaskBorderless | $.NSWindowStyleMaskNonactivatingPanel, $.NSBackingStoreBuffered, false);
  win.opaque = false; win.backgroundColor = $.NSColor.clearColor;
  win.level = $.NSStatusWindowLevel; win.ignoresMouseEvents = true;
  win.collectionBehavior = $.NSWindowCollectionBehaviorCanJoinAllSpaces | $.NSWindowCollectionBehaviorFullScreenAuxiliary;
  // Background: native HUD blur material
  const bg = $.NSVisualEffectView.alloc.initWithFrame($.NSMakeRect(0, 0, w, h));
  bg.material = $.NSVisualEffectMaterialHUDWindow; bg.state = $.NSVisualEffectStateActive;
  bg.wantsLayer = true; bg.layer.cornerRadius = 14; bg.layer.masksToBounds = true;
  label.setFrameOrigin($.NSMakePoint(24, (h - label.frame.size.height) / 2));
  bg.addSubview(label); win.contentView = bg;
  // Show, keep run loop alive for HUD_SECONDS, then exit (window disappears)
  win.orderFrontRegardless;
  $.NSRunLoop.currentRunLoop.runUntilDate($.NSDate.dateWithTimeIntervalSinceNow(secs));
}
JXA
echo "$msg"

