# Resume Support Document - CrowFeed

## What This Document Is
This document tracks the resume-ready accomplishments of the CrowFeed project and confirms that each claim is backed by implemented, tested, and demonstrated work. It is the bridge between the project proposal (`pop.md`) and the concise bullets in Section 3.

No CrowFeed hardware or software work is claimed as complete yet. Section 2 stays empty until tests in `test.md` have been run and evidence exists.

## Section 1: Initial Resume Bullets to Fulfill (Derived from `pop.md`)
These are the original target bullets from the proposal and stack definitions. They are not a claim that any line is done.

- Built CrowFeed, a portable outdoor crow-operated machine on a Raspberry Pi Zero 2 W: a large arcade button starts a round, a 3x3 slot spins on a ~5-inch display, audio cues play, and a win awards food.
- Implemented 3x3 slot play with vertically spinning columns that stay still while idle, row and column wins only, an editable `win_rate`, multi-food wins in one spin, and a continuous rectangle around each winning line.
- Built a four-food reward path for peanuts, blueberries, grapes, and mealworms, with 10 servings per food, servo-driven opening and dispense, and a stop when fewer than two foods remain or `total_reward_cutoff` is reached.
- Showed idle, spin, win, lose, and crow-readable out-of-food states on the ~5-inch display, and played matching audio cues for spin, column stop, win, reward drop, busy lock, and out-of-food.
- Streamed a Flask live camera view from Camera Module 3 Wide to a phone browser on the same Wi-Fi, with microphone audio synchronized to the live view, and with no cloud service and no custom phone app for the MVP.
- Designed and assembled a 3D-printed prototype enclosure with a crow-usable opening, crow-facing mic and speaker, module and breadboard electronics, and a portable rechargeable battery so the machine stays on while switched on.
- Used already-owned hardware first: headerless Pi Zero 2 W, Camera Module 3 Wide, Pi Zero 22-to-15 pin camera cable, 32GB+ microSD card, Hiwonder LFD-01M servo, 98Wh power bank, 5-inch HDMI display, keyboard, and mouse.

The Flutter phone app and training modes exist in the repository. Resume claims stay unclaimed until field evidence exists. Custom PCB work is still later.

## Section 2: Completed work (evidence-backed)
None yet. No implementation, test pass, or field demonstration is claimed.

## Section 3: Final Concise Resume Points
Draft target bullets only. These are not yet claimed as done. Use them on a resume only after Section 2 has matching evidence.

- Built a portable battery-powered crow feeder on Raspberry Pi Zero 2 W that a crow operates with an arcade button, a ~5-inch 3x3 slot display, and speaker audio cues.
- Implemented vertical 3x3 reels, row/column win detection, editable win rate, multi-food wins, and rectangle win highlights, then dispensed the matching food with a servo-driven opening.
- Enforced 10 servings per food and a total reward cutoff, stopped the machine when stock or the cutoff ran out, and showed a crow-readable out-of-food visual and sound.
- Streamed live camera video and synchronized microphone audio to a phone on Wi-Fi and ran the machine from a rechargeable battery in a 3D-printed outdoor prototype enclosure.
