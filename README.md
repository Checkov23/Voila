# Voilà

Point at something on your screen, and it lights up on your friend's screen.

![Left: Anna holds the key over a spell on her bar and picks the words with the mouse wheel. Right: the same spell lights up on Ben's bar, where it sits on another key](docs/pictures/point.jpg)

_Preview image, not an in-game screenshot: the addon's own windows over a scene made with the game's art._

"No, the other button. Further left. No, the small one." If you have ever explained the game to somebody over voice chat, you know how that goes. With Voilà you hold a key, move the mouse onto a spell, an item or a button and let go. The same thing lights up for your friend, even if it sits somewhere else on their screen. And if the window is still closed there, Voilà shows the way: open your bags, now this one.

**Both of you need the addon.** It is made for World of Warcraft: Forever.

**Voilà is new.** It has been checked in a simulator of the game's interface, in every language and with up to five players at once, but not in the running game yet. If something doesn't work for you, type `/voila report` and post the text [here](https://github.com/Checkov23/Voila/issues), with the error message if there is one.

## What it does

- **Point at nearly everything:** spells and items on the bars, in the spellbook and in the bags, talents, quests, gear, places on the map, characters, buttons, tabs, options and menus.
- **It finds the thing, not the spot:** your friend has Fireball on another key, on another page of the bar or only in the spellbook? That is where it lights up.
- **Words in everybody's own language:** turn the mouse wheel while you point and pick a phrase, "Press this" or "Don't sell this!". You read it in English, your friend in Korean. Or write your own words.
- **You see what becomes of it:** seen, on the way, done, or not there. Your friend answers with a click or two.
- **Look at your friend's bars and bags,** if they let you. Click something there, and it lights up on their screen.
- **Tours:** 14 short ones for beginners are built in. Record your own by pointing, play them, send them to a friend or pass them on as text.
- **Notes that stick:** leave a note on a spell, an item or a button, and it is there whenever you see it again. One for a friend waits until you are both online, or, if they are not on your friends list, until the two of you connect.
- **In a group:** show it to everybody at once.

<p>
<img src="docs/pictures/friend.jpg" width="49%" alt="Ben's whole screen: the button of the spellbook glows, a hand points at it, and the sign above it says Click here">
<img src="docs/pictures/way.jpg" width="49%" alt="Left: a closed bag glows, with the words Open this first. Right: the bags are open, and the item itself glows">
<img src="docs/pictures/mirror.jpg" width="49%" alt="Left: the window with Ben's bars and the list of phrases. Right: Blink glows on Ben's bar, with the words Save this for emergencies">
<img src="docs/pictures/languages.jpg" width="49%" alt="The same sign in nine languages">
<img src="docs/pictures/tours.jpg" width="49%" alt="Left: the list of tours. Right: the first step of a tour shows the button of the character window">
<img src="docs/pictures/notes.jpg" width="49%" alt="Left: a note from Anna on Fireball. Right: the question whether Cleo Winter may show you something">
</p>

_Preview images as well._

## Getting started

1. Install Voilà, both of you. By hand: take the ZIP from [the releases](https://github.com/Checkov23/Voila/releases), unpack it into `World of Warcraft\_forever_\Interface\AddOns` and restart the game.
2. Open the window with the button at the minimap or `/voila`, and choose the key you want to point with.
3. Hold the key, move the mouse onto something, turn the wheel for other words, let go. Voilà asks who it is for. If you'd rather not hold the key, tap it, move the mouse and click.
4. Your friend is asked whether you may show them things. If they choose "Always", the question does not come back. That is all.

Nobody there right now? "Try it alone" in the window shows how it looks on the other side.

| Command | |
|---|---|
| `/voila` | open or close the window |
| `/voila name` | connect to a player |
| `/voila key` | choose the key |
| `/voila demo` | try it alone |
| `/voila mirror` | your friend's bars and bags |
| `/voila tours`, `/voila notes`, `/voila options` | what they say |
| `/voila report` | what to send along when something lights up in the wrong place |
| `/voila off` | end the connection |

## Good to know

**Does it click or move anything?** No. It only shows. Every click stays yours.

**Can strangers light things up on my screen?** They have to ask first, and you answer: yes, always, not now or never. A plain yes holds until the connection ends or you log out. Until you say yes, strangers outside your group don't even learn that you have Voilà. "Never" is silent and stays. In the options you decide whether friends and your group have to ask at all.

**What does my friend see when I let them look?** Your bars with their keys, your bags, gear, spellbook, talents and quests. No gold, no names of other players, no chat, no mail. As long as they look, a sign at the top of your screen says so. Click it, and the first entry in the menu ends it.

**What happens in a fight?** Things light up in combat as well; in the options you can let them wait until the fight is over. In boss fights, and perhaps in some other places, the game holds back all messages between addons. Voilà tells you, and what you pointed at last goes out afterwards, unless that takes longer than ten minutes.

**What about trial accounts?** On a trial account, or once the game time has run out, addons can receive messages but not send any. So what you point at lights up for a friend who is still trying out the game. They just can't answer, point back or let you look at their bars and bags. Voilà usually tells them so when they try, and names it as a possible reason when you get no answer.

**Does it work with other addons for bars and bags?** Spells and items are also found on the bars of Bartender4, Dominos and ElvUI, no matter which of them each of you uses. In the window of a bag addon an item lights up once your friend's mouse is on it. Other buttons of an addon can be shown if both of you have it.

**Which languages?** English, German, French, Spanish, Portuguese, Russian, Korean and Chinese (simplified and traditional). Italian is included too, for the day the game gets it. If a phrase sounds odd in yours, please tell me.

**With a controller?** Voilà brings windows and menus of its own, so it works in controller mode as well. For pointing you still need the mouse.

**Something lights up in the wrong place?** Point at it again, type `/voila report` and [open an issue](https://github.com/Checkov23/Voila/issues) with the text. There are no player names in it.

## License

Copyright (c) 2026 Checkov23, GNU GPL version 3 or later. Code, drawings and texts are my own. The font is Roboto, under the SIL Open Font License 1.1. Icons of spells, items, classes and quests are the game's own: they are shown from the game and are not part of the download. The preview images show art of World of Warcraft, as any screenshot does; it is not part of the download either. World of Warcraft is a trademark of Blizzard Entertainment; Voilà has nothing to do with Blizzard.
