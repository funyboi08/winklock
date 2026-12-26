# What's new

## 0.1.0

The first public version. Free and open source under the Apache License 2.0.

**Install**
- Download `Winklock.dmg` and drag the app to Applications, or install and update with one command in Terminal.

**Face unlock**
- Tap the face icon on the lock screen, look, and wink or blink. The camera stays off until you tap.
- The unlock animation comes out of the notch, with a sound.
- Face registration guides you left, right and round a circle, and ends with a wink or blink.
- Save up to three looks, for example with and without glasses.

**Password pop-ups of apps**
- New option, off at first: when macOS asks for your password or fingerprint, wink or blink twice instead of typing.
- Works in the macOS pop-ups for a fingerprint or administrator password, the Passwords app, System Settings, and notes locked with your Mac password.
- The camera stays off if a pop-up takes only a finger.
- The scan starts by itself. If it fails, the face icon stays at the notch, and a tap tries again.

**Screens and cameras**
- Choose the MacBook camera or a webcam that is plugged in.
- Choose which connected screen shows the face icon and the animation.

**Security**
- Three levels of face match. In 8.5 million tries with public photos, no stranger was accepted at any of them.
- It notices when a photo is tilted, folded or covered to fake a blink. In a simulated test, 3 of 350 such tricks still worked, down from 132 before these checks.
- After five failed scans, or one rejected password, it stops until you unlock another way.

**Privacy**
- No network code, no account and no analytics. Your face is kept as numbers and your password is encrypted, both in your Mac's Keychain. Camera pictures are never saved.

**Good to know**
- Winklock is not notarised by Apple. If you use the DMG, allow it once in **System Settings > Privacy & Security > Open Anyway**.
- You need a MacBook with Apple silicon.
- After a restart or shutdown, macOS needs your typed password once.
- A good video of you, or an identical twin, could still fool it.
- Face unlock for apps cannot answer the App Store, passkeys or Apple Pay, which take only a finger or another password. It also leaves an app's or website's own password and `sudo` in Terminal alone.
- External webcams and a closed lid have not been tested on real hardware yet. Please open an issue if something does not work.
