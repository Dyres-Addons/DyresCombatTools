# Changelog

Player-facing changes for each Dyre's Threat and Combat Tools release, newest
first. The release builder copies the section for the TOC version into the
GitHub release notes and the CurseForge changelog, and fails if that section
is missing.

## 1.8.0
### Other changes
- The swing timer is tidier out of combat if you set Show to Always. With no enemy targeted, it's just your bar: no empty line above it, no leftover red and orange zones, and a grey edge on the Tactical theme instead of red. If you use the cast bar, a cast takes the bar's place, so the box doesn't jump. It looks the same as before in a fight.

## 1.7.1
### Fixes
- Threat labels and pull bars show on Platynator's nameplates again. Its latest update made the game refuse them, and you got an error with every enemy nameplate instead. Thanks to Museikage on CurseForge for the report!

## 1.7.0
### Other changes
- The swing timer and pet taunt warning settings can now show up in a class AddOn's settings too, so you can change them there or here.

## 1.6.1
### Other changes
- The pull bars under nameplates are now 6 px thick by default, twice what they were. At 3 px they were easy to miss, and at 6 you can see at a glance who's closing in on your threat. If you set any height but 3, yours stays. The slider now goes up to 12 px.

## 1.6.0
### Features
- You can make the pull bars under nameplates thicker or thinner. Set "Pull bar height" under Group Warnings. Thanks to dyne221 on CurseForge for the idea.

## 1.5.1
### Other changes
- New players start with the swing timer just under their character and the tank bar at the top of the screen, where I keep mine. If you already play with DCT, your swing timer and tank bar stay right where they are.

## 1.5.0
### Features
- The swing timer can show your own cast bar, right at its top and lined up with the swing bars, so you don't have to line up the game's cast bar by hand anymore. The spell name shows under the bar and the cast time to its right, like the game's own bar, and the swing bars never move when you cast. Turn on "Cast bar" in the Swing Timer settings, and turn on "Hide the game's cast bar" if you only want ours. If your swing timer sits next to your target frame, move the time with "Cast time". For WoW: Forever.
- The Tactical theme has rounded corners now.
- Wand users who spam a Shoot macro get a red zone at the end of the wand's bar, like the Hunter's Auto Shot zone. Stop moving before it and your next shot comes on time. It says HOLD STILL in the zone and STOP if you move there. You pick how long it is with "Wand: red zone (seconds)" in the Swing Timer settings, from 0.2 to 1 second (0.5 by default), because everyone's timing is a bit different. Thanks to apancy on CurseForge for the idea.

## 1.3.0

### Features
- Wand users get a cue too. Moving stops your wand's Shoot until you press it again. Now, when a move in combat stops it, the swing timer box turns red and says SHOOT STOPPED until you shoot again. Thanks to apancy on CurseForge for asking.

## 1.2.0

### Features
- The threat labels on nameplates are twice as big by default and sit a little further from the health bar, so you can read them at a glance. The size slider keeps its range, and 100% is now the new, bigger size. If you picked your own size before, it looks the same as it did.

## 1.1.0

### Features
- The tank button bar can be a row or a column: Layout in the Tank Tools settings (Horizontal or Vertical). It needs Dyre's Toolkit 2.18.0 or later; with an older Toolkit the bar stays a row.

## 1.0.1

### Fixes
- The pet taunt warning's sample, shown while frames are unlocked, now names your class's pet taunts in your game's language (a Warlock sees Torment and Suffering, not Growl), worded as the real warning.
- Every settings tooltip is now one short sentence.

## 1.0.0

### Features
- First release. The threat labels and sounds, pull bars, Pet Taunt warning, tank button bar (marks, pings, pull), pull countdown, and swing timer with its range box move here from Dyre's Toolkit, so the Toolkit is a quiet shared library again. Each part has its own switch.
- Your settings come with you: at its first login on a character, this AddOn copies that character's threat, tank, and swing timer settings from Dyre's Toolkit, once.
- The swing timer shows in combat by default. If you turned it off in Dyre's Toolkit, it stays off.
- Your key bindings for the tank buttons stay: the binding names are the same.
- One Skull key: Skull marks the mob under your mouse, else your target, as Next marker does. A key you bound to the old "Skull the mob under your mouse" does the same. Skull and ping marks and pings Attack on that same mob. They are under Key Bindings > AddOns > Dyre's Threat and Combat Tools.
- `/dct` opens the settings, under Options > AddOns > Dyre's AddOns > Threat and Combat Tools.

### Other changes
- Needs Dyre's Toolkit 2.16.0 or later. With an older Dyre's Toolkit, which still has these features, this AddOn stays off, so nothing shows or sounds twice. Update Dyre's Toolkit when 2.16.0 is out and this AddOn turns on.
