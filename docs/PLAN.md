# Winklock: plan and design

Look at your MacBook, wink, and it unlocks.

## Goals

| Goal | Target | How |
|---|---|---|
| Tiny download | under 1 MB | No bundled model. Uses the face recognition engine already inside macOS |
| Low memory | under 30 MB idle | The menu bar app never loads the camera or a model |
| Fast | recognised in under 1 s after the camera starts | Models load in parallel with the camera |
| Accurate | no stranger accepted in testing | High threshold, several matching frames in a row, measured on public photos |
| Private | nothing leaves the Mac | No network code at all |

## Structure

One small binary, three roles. Each role is its own process.

| Role | Runs | Job |
|---|---|---|
| Agent | always | Menu bar item, shows the face icon on the lock screen, plays animation and sound, enters the password |
| `--scan` | only while looking for you | Opens the camera, recognises you, checks for a wink, reports back, quits |
| `--settings` | only while the window is open | Setup, enrolment, options |

When a scan or the settings window ends, its process quits, so macOS gets all of that memory back.

## Unlock flow

1. The screen locks and a face icon appears at the top of the MacBook screen, or of the display picked in the settings. The camera is off.
2. You tap the icon. The agent starts `--scan`, checks that it is the same signed code as itself, and sends it the face template.
3. The scanner needs several matching frames in a row, then a wink or blink from that same tracked face.
4. The agent confirms the Mac is still on the lock screen, reads the password from the Keychain, and enters it.
5. The spinning rings become a circle with a tick, the chime plays, and the scanner is already gone.

## Security decisions

- **Password:** login Keychain, readable without a prompt only by this exact build of the app. Read at the moment of use, then wiped.
- **Face template:** 128 numbers, not a photo. Kept in the Keychain too, so another program cannot swap in a different face.
- **Built-in camera by default:** an external camera is used only if the owner picked it, matched by its ID or as the only one of its model. Others and virtual cameras are ignored. A device that copies the picked webcam's identity could still feed in a video, so the settings say that a webcam is a little less safe.
- **Password pop-ups of apps (optional):** only `coreautha`, `SecurityAgent`, and Apple's Passwords, System Settings and Notes, checked against Apple's signature before the scan and again before filling in. The password is set through Accessibility on that one process, never typed into whatever is in front. `PromptRules` decides whether the Mac password belongs there, and leaves anything unclear alone. The question is read before the camera starts, so a pop-up that takes only a finger does not start a scan. Passwords, System Settings and Notes ask in their own windows, so while one of them is in front Winklock reads whether it asks now. Lists, text and web pages inside them are skipped, so nothing that a person or website wrote can pass for a question. Browsers are left out, because a website can put its own words into a password dialog. A password that was refused is never sent again. A wink or two quick blinks are needed, because a natural blink must not approve anything. A password that is not accepted is never tried again until the next unlock.
- **Wink or blink:** a still photo cannot do it. While an eye is closed, the rest of the face must keep its shape and size, and the eyelid must show some detail. This stops a photo that is tilted, folded or covered.
- **Limits:** five failed scans, or one rejected password, turns face unlock off until you unlock another way.
- **Settings are protected:** Touch ID or the Mac password is needed to open them after setup.
- **Fails closed:** if Apple changes the engine, Winklock stops matching and asks you to enrol again.
- **Hardened runtime:** other programs cannot inject code into it.

## Known limits

- A normal webcam has no depth sensor. A good video of you, played to the camera, may fool it.
- Identical twins and very close lookalikes may be accepted.
- After a restart or shutdown, macOS needs the typed password once. FileVault keeps the disk locked until then, so no app can run. Winklock starts right after login.
- It uses private Apple interfaces (the face engine and the lock screen overlay), so it cannot go on the Mac App Store, and a macOS update may break it.
