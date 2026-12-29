# KeyChang

A macOS menu-bar app for people who type in **English, French and Russian**. It fixes words typed in the
wrong keyboard layout: type a word and a space, and it turns into the one you meant, with the layout
switched for you.

| You typed | You get | |
|---|---|---|
| `руддщ` | `hello` | English |
| `ещгощгкы` | `toujours` | French |
| `ghbdtn` | `привет` | Russian |

English and French share the ABC layout, so a word is converted between that layout and the Russian one.
All three languages are on from the start; the menu's Languages lets you untick any.

**[Download KeyChang.dmg](https://github.com/ARFARAR/KeyChang/releases/latest)** · beta · macOS 14 or
newer, Apple Silicon · [Français](README.fr.md) · [Русский](README.ru.md)

## Install

1. Open the `.dmg` and drag KeyChang onto the Applications folder next to it.
2. Open KeyChang from Applications. macOS refuses the first time: the app is signed by its author, not
   by a developer registered with Apple, and Apple has not checked it. Close that window.
3. Open System Settings → Privacy & Security, scroll down to Security and press **Open Anyway**. The
   button stays for about an hour after step 2.
4. Grant the one permission it needs, below.

You need the ABC layout, for English and French, and a Russian one enabled in System
Settings → Keyboard → Input Sources.

### The permission

KeyChang needs one permission, and macOS words it alarmingly. That is fair: an app with it can see what you
type and type for you. KeyChang needs the first to notice a word in the wrong layout and the second to
replace it; until you grant it, the app sees no keys and corrects nothing. What keeps it honest is
[below](#why-it-is-safe-by-design).

**macOS 27.3 or newer.** The menu's **Grant Access…** opens System Settings → Privacy & Security → **System &
App Protection Override**. There:

1. Press **+** and pick KeyChang: under **Recently Requested**, or with **Choose App…** from Applications.
2. Choose **Override System Protections**, not **Choose Apps**: that one would limit KeyChang to the apps you list.
3. Confirm each of the five warnings, press **Allow System & App Protection Override** and enter your password.

**Older macOS.** The same menu item opens the section called **Accessibility** (in macOS 27.0–27.2 **Device
Control and Data Access**): turn KeyChang on in its list. A permission given there stays valid after an update to 27.3.

It never asks for Input Monitoring, Screen Recording, Full Disk Access, the microphone, the camera or
your contacts. If something calling itself KeyChang does, it is not this app.

**Quit KeyChang from its menu before you turn the permission off or remove it from the list.** Taking it
away from a running app that filters the keyboard can freeze typing.

## Use

Just type. A word is checked when you end it with a Space or a Tab.

- **Double press of the right ⌥** right after a correction undoes it. At any other time it converts the
  last word by hand; pressed again, it turns the same word back. With no last word known, after a click
  for example, it converts the selection.
- **It learns from you.** A word you leave undone is never corrected again. A word converted by hand three
  times converts by itself.
- **Languages** in the menu: tick the ones it corrects between. Two or more, all of them with each other;
  one or none, it corrects nothing by itself. English, French and Russian are ticked from the start.
- **French** is typed on the ABC layout. Accents are never added: «акфтсфшы» becomes `francais`. A word
  with a letter typed through ⌥ (é, ç, œ) is never touched.
- **Menu Language**: English, French or Russian; the system's until you pick one.
- **Open Glossary…**: your own list of words to leave alone, one a line.
- **Launch at Login** is off until you tick it.
- **New Version 0.5! Update?** appears at the top of the menu when there is one. One click downloads it,
  checks it, replaces the app and starts it again; you need not grant the access anew. **Check for Updates
  Daily** can be unticked; **Check for Updates Now** asks at once, and the answer is the first line when you
  open the menu again.

It leaves alone password fields, a word ended with Return, and, unless you switch it off, lists and
tables.

### Your dictionary is open, on purpose

The words KeyChang learns from you are not hidden in a database. They are lines in a plain text file you can
read and edit: **Open Glossary…** in the menu, or `~/Library/Application Support/KeyChang/glossary.txt`. This
is deliberate: you can see everything the app remembers about you, and change it.

- **Three conversions by hand make a rule.** Each time you convert a word with the double ⌥ and leave it so,
  its count goes up by one. At **3** the app remembers that this combination of letters must **always** be
  converted to the other layout, whatever its other checks say.
- The count is kept as `typed -> converted count`:

  ```
  ытса -> sncf 2
  ```

- Write `3` yourself, and the rule works at once. Delete the line, and it is forgotten. The app picks the
  change up when you save the file; no restart is needed.
- The spelling counts exactly: `ытса` and `Ытса` are two different entries.
- A double ⌥ right after such a conversion takes it back and, if you leave it so, forgets the rule.
- A word on a line of its own is the opposite: it is never corrected.

## How it works

```
key press → event tap → session → decider → replacement → your app
```

1. An **event tap** gets each key press before the app in front does.
2. The **session** keeps the keys of the word being typed, and up to 30 words before it so that Backspace
   can go back to them. A click, an arrow key, Return or a change of app clears them.
3. At a Space or a Tab the **decider** asks what the same keys mean in each layout. A word its own language
   knows stays. Otherwise it looks at frequency lists of 50,000 words a language, the macOS spell checker,
   your glossary and, for words nobody knows, a letter model built from the same lists. When in doubt it
   leaves the word as typed.
4. A **replacement** is typed as key presses: Backspaces, then the word. Keys you press in those few
   milliseconds are held and passed on in order. The clipboard is not used.

The decider and the session are pure logic with no macOS calls. The author's tests include a simulator that
types 120,000 random events. On the lists used for tuning, about 98–99 % of words typed in the wrong layout
are corrected, and at most 0.03 % of correct ones are changed by mistake; real text will differ.

## Why it is safe by design

An app that sees the keyboard has to earn trust. These are properties of the code, which you can check:

- **The network is for updates only.** At launch and once a day the app asks GitHub for the latest release;
  untick **Check for Updates Daily** and it asks only when you choose **Check for Updates Now**. The request
  says nothing about you or your typing; GitHub sees your IP address, as any site does. The networking code is
  one module, `Sources/KeyChangUpdate`, which has no access to the modules that see keys. No analytics, no
  crash reports.
- **An update must carry the author's signature.** The app installs only a newer version signed with the same
  certificate as itself. Whoever broke into the GitHub account could not send you their own app this way.
- **No third-party code.** The package has no dependencies: only Swift and macOS itself.
- **What you type is not stored.** The words before the caret live in memory only and are forgotten at a
  click, Return or change of app. On disk there are the settings and your glossary, a plain text file in
  `~/Library/Application Support/KeyChang`: words you undid and words you converted by hand, with a count.
- **The log holds no text**: only counts, timings, layout names and reasons such as `known-elsewhere`.
- **Passwords are guarded twice.** In password fields macOS turns on Secure Input and gives the app no
  keys. Besides that, KeyChang asks what kind of field has the focus before a word's first letter and
  before typing anything; in a password field it remembers and types nothing.
- **Keys are not lost.** Held keys are released when the replacement is done, and by a timer if it never
  reports back. If macOS takes the permission away, the app stops its event tap by itself.
- **Hardened Runtime, no entitlements.** Other programs cannot inject a library or attach a debugger.

What it does not promise:

- Apps that do not say what kind of field has the focus, some Electron apps among them, are guarded by the
  first of the two password layers only.
- Words missing from the lists are passed to the macOS spell checker, a system service of Apple's.
- **Convert Selection via Clipboard** is off. If you turn it on, the selected text passes through the
  clipboard and may stay in a clipboard manager's history.
- When it starts it runs your login shell once to read `PATH`, so that names of installed commands are left alone.
- It is not sandboxed and not notarized by Apple. If you would rather not trust the build, check its SHA-256
  against the release page or build it yourself. A copy you signed yourself does not take our updates: change
  the two addresses in `Bundle/Info.plist` to your own.

## Build

macOS 14 or newer and the Swift 6 Command Line Tools; Xcode is not needed.

```sh
make signing-cert   # once: a local signing identity, so macOS keeps the Accessibility grant
make run            # build, sign and start the app
make dist           # the .dmg; Finder lays out its window, so macOS may ask to let Terminal control it
```

`Sources/KeyChangCore` holds the pure logic, `Sources/KeyChangMac` everything macOS, `Sources/KeyChang`
the app. Marks such as D3, F15, I5, K4 or P8 in the comments point to the author's working documents,
which are not published; neither are the tests.

## License

Copyright 2026 Aleksei Riapolov. [Apache License 2.0](LICENSE): you may use, change and
redistribute KeyChang and your forks of it. Keep the copyright notices and the [NOTICE](NOTICE) file
that names the original author, and mark the files you changed.

The word lists in `Data/frequency` are a third party's, under
[CC-BY-SA-4.0](Data/frequency/LICENSE.md).
