# Security

Please report security problems privately, using **Report a vulnerability** on this repository's **Security** tab. If you do not see that button, open an issue that only asks for a private contact, without any details of the problem.

## What Winklock is meant to stop

- Someone else unlocking your Mac with their own face
- A printed or on-screen still photo of you, also when it is tilted, folded or partly covered to fake a blink, unless you choose "Just look". In [our tests](docs/ACCURACY.md) 3 of 350 such tricks on new photos still worked. "Wink only" stopped all of them
- Another program on your Mac reading the stored password or swapping the saved face
- A fake password question, made by an app or a website, collecting your password through Winklock
- An app being approved because you happened to blink
- A virtual camera, or a webcam you did not pick, feeding in a recording

## What it does not stop

- A good video of you played to the camera, or a realistic mask
- If you picked a webcam: a device that copies its identity and is plugged in instead of it. The built-in camera does not have this risk
- An identical twin or very close lookalike. Young children look more alike to it than adults do
- You approving a real pop-up from a bad app. With face unlock for apps turned on, read what it asks before you wink
- Someone who already knows your password, or malware that already controls your account

If any of these matter to you, use Touch ID or your password instead.
