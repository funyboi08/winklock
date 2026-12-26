<p align="center"><img src="docs/images/icon.png" width="120" alt="Winklock icon: a winking padlock"></p>
<h1 align="center">Winklock</h1>
<p align="center">Tap the face icon, wink, and your MacBook unlocks.</p>
<p align="center"><img src="docs/images/demo.gif" width="720" alt="A MacBook lock screen. A face icon under the notch is clicked, two green rings spin, the words Wink to unlock appear, then a tick, and the desktop opens"></p>

<p align="center"><a href="../../releases/latest"><b>Download for Mac</b></a> · <a href="#video">Video</a> · <a href="CHANGELOG.md">What's new</a> · <a href="LICENSE">Apache 2.0 licence</a></p>

Winklock is a tiny, free and open source menu bar app that unlocks your Mac with your face.

```bash
curl -fsSL https://raw.githubusercontent.com/funyboi08/winklock/main/scripts/install.sh | bash
```

## Features

- **Face unlock on the lock screen:** tap the icon, look, and wink or blink. The camera stays off until you tap.
- **Face unlock for apps:** when an app makes macOS ask for your password or fingerprint, approve it with your face. You turn this on in the settings.
- **Unlock animation and sounds:** they come out of the notch, and you can turn both off.
- **Guided face registration:** turn left, turn right, complete the circle, then wink or blink.
- **Works with your desk:** pick an external webcam, and show face unlock on any connected monitor.
- **Your choice of strictness:** three levels of face match, and wink, blink or just look.
- **Tiny:** the app is under 1 MB. It uses the face recognition engine already inside macOS instead of shipping its own.
- **Light:** about 13 MB of memory while idle. The camera and face engine run in a separate process that quits after each scan.
- **Strict:** tested on [20,000 public photos](docs/ACCURACY.md). In 8.5 million tries, no stranger was accepted.
- **Hard to fool with a photo:** it notices when a photo is tilted, folded or covered to fake a blink.
- **Private:** there is no network code. Your face is stored as numbers in your Keychain, never as a photo.

> [!IMPORTANT]
> Winklock is a convenience, not a replacement for Touch ID. A MacBook camera has no depth sensor, so a good
> **video** of you could fool it. Do not rely on it to protect a Mac that someone may target.

## Video

Turn the sound on. The screen in it is drawn, and the animations and sounds are the real ones of the app.

https://github.com/user-attachments/assets/4e027fc7-f98d-4a77-a024-0516e3d5c4d0

## Pictures

| Tap the icon | Wink |
|---|---|
| <img src="docs/images/video-tap.png" width="400" alt="The face icon under the notch on a lock screen"> | <img src="docs/images/video-wink.png" width="400" alt="Green rings and the words Wink to unlock"> |
| **You're in** | **Works in apps too** |
| <img src="docs/images/video-unlocked.png" width="400" alt="A green circle with a tick"> | <img src="docs/images/video-apps.png" width="400" alt="A password question of an app, with the words Wink or blink twice under the notch"> |

| Settings | Register your face | Done |
|---|---|---|
| <img src="docs/images/settings.png" width="250" alt="Settings with unlock method, face match, sounds, animation, camera and screen"> | <img src="docs/images/register.png" width="250" alt="Register Your Face, with a face inside a ring of marks"> | <img src="docs/images/registered.png" width="250" alt="Your Face Is Registered, with a green tick"> |

## Install

You need a MacBook with Apple silicon. Winklock is developed and tested on macOS 27. It is built to run on macOS 14 and later, but older versions have not been tested.

### With one command

Open **Terminal**, paste this and press Return:

```bash
curl -fsSL https://raw.githubusercontent.com/funyboi08/winklock/main/scripts/install.sh | bash
```

It downloads the latest release, checks that the download is complete, copies Winklock to your Applications folder and opens it. It never asks for your password. You can [read the script](scripts/install.sh) first. To update later, quit Winklock and run the same command again.

Winklock is not notarised by Apple. macOS warns about that only for apps downloaded with a browser, so with this command you do not see the warning.

### With the DMG

1. Download `Winklock.dmg` from the [latest release](../../releases/latest) and open it.
2. Drag **Winklock** onto **Applications**, then open it from there.
3. macOS blocks it the first time, because it is not notarised by Apple. Go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

### Set it up

Winklock takes you through four steps: camera access, Accessibility access, your face and your password.

To register your face, look straight ahead, turn left, turn right, then move your head round until the circle is complete. Finish by winking or blinking twice.

### Or build it yourself

You only need Apple's Command Line Tools, not Xcode.

```bash
scripts/build.sh
```

The app is created at `build/Winklock.app`.

## Use

1. Lock your Mac. A small face icon appears at the top of the screen.
2. Tap the icon, look at the screen, and wink.

The camera stays off until you tap.

### When an app asks for your password

Turn on **Use when apps or macOS ask for your password** in the settings. It is off at first.

When macOS then asks for your password or fingerprint, the face icon appears at the notch and the scan starts by itself. **Wink, or blink twice**, and Winklock fills in your password. One natural blink is not enough, so you cannot approve something by accident. If it does not recognise you, the icon stays there. Tap it to try again, or use your finger or password as usual.

It answers a question if the password of your Mac is an accepted answer:

| Where | Face unlock |
| --- | --- |
| The macOS pop-ups for a fingerprint or administrator password: installing apps, Keychain Access, Disk Utility, password managers and browsers that use them | Yes |
| Apple's Passwords app, also in the menu bar | Yes |
| Changes in System Settings | Yes |
| Notes that are locked with your Mac password | Yes |
| Keychain questions with **Allow** and **Always Allow** | Fills in the password, you choose the button |
| **Get** and purchases in the App Store | No, Apple takes only a finger or the password of your Apple Account |
| Passkeys, while your Mac has a fingerprint saved | No, Apple takes only a finger |
| Apple Pay, an app's or website's own password, notes with a password of their own, `sudo` in Terminal | No |

- If a pop-up takes only a finger, the camera stays off.
- To get free apps without any question, open **System Settings › your name › Media & Purchases**, turn off **Use Touch ID for Purchases**, and set **Free Downloads** to **Never Require**.
- Winklock's own settings still need your finger or password.

### With a monitor or a webcam

The settings list what is plugged in now, and you choose:

- **Camera:** the MacBook camera or a webcam on a cable. iPhones and virtual cameras are not listed.
- **Show face unlock on:** the MacBook screen or one of your monitors. If you mirror your displays, macOS shows the same picture on both.

To unlock with the lid closed, pick a webcam. If what you picked is unplugged, Winklock goes back to the MacBook's own camera and screen. A webcam you did not pick is never used.

| Setting | What it does |
|---|---|
| Wink or blink | The default. A wink is instant, and a natural blink works too |
| Wink only | Unlocks only when you mean it |
| Just look | Fastest, but a photo of you could unlock the Mac |
| Face match | Strict is the default. Standard misses you less often. Extra strict leaves fewer chances for a lookalike |
| Add a Look | Save up to three, for example with and without glasses |

### After a restart or shutdown

Type your password once. Then face unlock works again, if **Open at login** is on.

No app can skip that first password, and Touch ID needs it too. With FileVault on, your disk is still locked at that point, so Winklock cannot start until you have typed it.

## How it works

1. **You tap the icon.** Only then does the camera start, in a separate process.
2. **It finds your face.** The face engine that is already inside macOS turns each picture into 128 numbers. Winklock compares them with the numbers it saved when you registered.
3. **It checks that you are there.** Several pictures in a row must match, and the same face must wink or blink.
4. **It fills in your password.** Winklock reads your Mac password from the Keychain and enters it for you, as if you had typed it. macOS still does the unlocking.
5. **It forgets.** The camera process quits, the pictures are gone, and the copy of the password in memory is wiped.

## How your data is kept safe

| Your data | Where it is | Who gets it |
|---|---|---|
| Camera pictures | Only in memory, during a scan | Nobody. They are never saved |
| Your face | A set of 128 numbers for each saved look, not a photo, in your Mac's Keychain | Only Winklock |
| Your Mac password | Encrypted in your Mac's Keychain | Only Winklock. It hands it to the macOS lock screen, or to a password question you approve with a wink |
| Usage data | Not collected | Nobody |

- **Nothing leaves your Mac.** The app has no network code, no account, no analytics and no ads. You can check this in the source.
- **Only this exact build can read your data without asking you.** macOS ties the Keychain items to the signature of the app. A changed copy of Winklock cannot use them.
- **You can delete everything.** Choose **Remove My Face and Password** in the settings.

## How it stops other people

- **Other faces:** no stranger was accepted in [8.5 million tries](docs/ACCURACY.md) with public photos. After five failed scans, or one rejected password, it stops until you unlock another way.
- **Photos of you:** a still photo cannot wink. It also notices when a photo is tilted, folded or covered to fake a blink. In a simulated test, 3 of 350 such tricks still worked, and none with **Wink only**.
- **Fake password questions:** it checks Apple's signature on the program that asks, and hands the password only to that program. It never fills in a page in a browser, because a website could copy such a question. It leaves questions for other accounts, PINs, new passwords and files alone.
- **Wrong moment:** on the lock screen, it checks again that the Mac is really locked right before it enters the password.
- **Fake cameras:** only the built-in camera is used, unless you pick a webcam yourself. Then only that one is used. Virtual cameras are always ignored.
- **Someone at your open Mac:** the settings need Touch ID or your Mac password.
- **Other programs:** the hardened runtime of macOS stops them from putting their own code into Winklock.

### What it cannot stop

A good **video** of you, a realistic mask, an identical twin, or malware that already controls your account. If that worries you, use Touch ID.

The full design and its limits are in [docs/PLAN.md](docs/PLAN.md). To report a problem, see [SECURITY.md](SECURITY.md).

## If something is not working

- **It asks for setup again after an update.** Each build has its own signature, so macOS keeps the old password and face from the new build. Add them again.
- **Accessibility is on, but Winklock says it is needed.** In **System Settings > Privacy & Security > Accessibility**, remove Winklock with the minus button, then allow it again.
- **You want less movement.** Turn off **Play the unlock animation** in the settings. You then get still pictures that fade in and out. This is not linked to Reduce Motion in macOS.
- **There is no face icon on the lock screen.** Click the Winklock icon in the menu bar. The first line says what is missing.
- **It often misses you.** Use **Add a Look** in the light where it fails.

To uninstall, choose **Remove My Face and Password** in the settings, quit Winklock, and delete the app.

## For developers

```bash
swift test
```

| Folder | Contents |
|---|---|
| `Sources/WinklockCore` | The unlock rules, with no camera or interface code |
| `Sources/FaceEngine` | Wrapper around Apple's face engine |
| `Sources/WinklockArt` | The unlock animation, the padlock icon and the sounds, all drawn and synthesised in code |
| `Sources/Winklock` | The app |
| `Sources/winklock-dev` | Accuracy test and icon renderer, not shipped |

Winklock uses two private Apple interfaces: `VNCreateFaceprintRequest` for recognition, and SkyLight for drawing above the lock screen. It cannot go on the Mac App Store, and a macOS update could break it. If that happens it stops matching, and your password still works.

## Licence

Winklock is open source under the [Apache License 2.0](LICENSE). You may use, change and share it, also commercially, as long as you keep the licence and the [NOTICE](NOTICE) file, and say what you changed.
