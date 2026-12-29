KeyChang — beta

For people who type in English, French and Russian. Fixes words typed in the wrong keyboard layout: after
a space «руддщ» becomes "hello", «ещгощгкы» becomes "toujours", "ghbdtn" becomes «привет», and the layout
switches by itself. It lives in the menu bar.

You need: a Mac with Apple Silicon, macOS 14 or newer, the ABC layout (for English and French) and a
Russian one enabled.


INSTALL

1. Drag KeyChang onto the Applications folder in this window.
2. Open it from Applications. macOS will refuse: the app is signed by me, not by a developer registered
   with Apple. Close that window.
3. System Settings → Privacy & Security → scroll down to Security → Open Anyway → enter your password.
   The button stays for about an hour after step 2.
   The same with one command in Terminal:
       xattr -dr com.apple.quarantine /Applications/KeyChang.app
4. The KeyChang icon appears in the menu bar. In its menu choose "Grant Access…". Without this
   permission the app sees no key presses and corrects nothing. It needs no other.
   macOS 27.3 or newer: System & App Protection Override opens. Press +, pick KeyChang, choose "Override
   System Protections" (not "Choose Apps"), confirm the five warnings, press "Allow System & App Protection
   Override" and enter your password. The warnings are fair: an app with this permission can see what you
   type. KeyChang needs that to find a word in the wrong layout, and stores and sends none of it.
   Older macOS: turn KeyChang on in the Accessibility list.


HOW TO USE

Just type. A word is checked when you put a Space or a Tab after it.

What is corrected by itself:
- words of three letters or more typed in the wrong layout: «руддщ» → "hello", "ghbdtn" → «привет»;
- French words the same way: «ещгощгкы» → "toujours". Type French on the ABC layout. Accents are not added;
- words of one letter: English «ф» → "a", «ш» → "i"; Russian "f" → «а», "d" → «в», "b" → «и»,
  "c" → «с», "e" → «у», "j" → «о», "r" → «к», "z" → «я». The price: a lone English letter, as in "plan b",
  becomes Russian too; the gesture below undoes it;
- short words next to others: «шы» → "is" after an English word, "yt" → «не» after a Russian one;
- two-letter commands: «ды» → "ls", «св» → "cd" (the layout stays);
- a word in capitals, if it makes a frequent word or a term: «ФКЬ» → "ARM".

What is not corrected:
- a word ended with Return and no space;
- a word with a letter typed through ⌥ or by holding a key ("été", "ça");
- anything in password fields and, while "Don't Correct in Lists and Tables" is ticked, in lists;
- the first word after a left or right arrow and after a forward Delete: you are most likely editing a
  letter inside a word.

The gesture, a double press of the right ⌥ (Option):
- right after a correction it undoes it. If you leave the word so, it goes to your glossary and is not
  corrected again; one more double press brings the correction back, and nothing is recorded;
- at any other time it converts the last word to the other layout. Pressed again and again, it turns only
  that word, there and back;
- if the app knows no last word (you have just clicked or switched windows), it converts the selection.

The app learns from the words you convert: after three conversions of the same spelling by hand, it always
converts that word by itself. The dictionary is open on purpose: "Open Glossary…" shows a plain text file
with everything the app remembers, in lines such as «ытса -> sncf 2», where 2 is the count. Delete a
line to forget it, or write 3 to make the rule work at once. The gesture right after such a conversion
undoes it and resets the count.

The menu:
- Languages: tick the ones to correct between. English, French and Russian are ticked at
  first. With two or more ticked it corrects between all of them; with one or none it corrects nothing by
  itself;
- Menu Language: English, French or Russian; the system's until you pick one;
- Open Glossary…: your words and terms to leave alone, one a line;
- Launch at Login: off until you tick it;
- Check for Updates Daily: once a day the app asks GitHub for the latest version; untick it to stop that;
- Check for Updates Now: asks at once; open the menu again to read the answer in its first line;
- Turn Off pauses the app, Quit ends it.


IMPORTANT

- Do not take the permission away from KeyChang while it runs: choose Quit in its menu first. Otherwise typing may freeze.
- What you type is not stored or sent anywhere: the network is used for updates only. On disk the app keeps
  only its settings and your glossary (~/Library/Application Support/KeyChang): the words you undid by
  gesture and the words you converted by gesture, with a count. Nothing else you type goes there.


UPDATE AND REMOVE

- Update: when there is a new version, the menu begins with "New Version …! Update?". Click it: the app
  replaces itself and starts again. It takes only versions signed by me. You need not grant the access
  again. If you have 0.3, do it by hand once: Quit, replace KeyChang.app in Applications, repeat steps 2–3.
- Remove: Quit, delete KeyChang.app, then remove KeyChang from the list where you granted the access.


This is a beta. If something was corrected for no reason or was not corrected, tell me what you typed and
in which app: https://github.com/ARFARAR/KeyChang/issues
