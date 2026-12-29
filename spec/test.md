# CrowFeed Test Plan

## 1. Purpose
Verify that the finished CrowFeed crow machine satisfies the MVP: a portable, battery-powered outdoor prototype that boots into the slot app, accepts an arcade-button press, spins a 3x3 slot on a ~5-inch display, plays audio cues, highlights and dispenses row/column wins, shows and counts the rolls left, enforces stock of 10 servings per food, `total_reward_cutoff`, and `roll_limit`, shows a crow-readable out-of-food visual and sound, and lets a phone watch the live camera with synchronized microphone audio on Wi-Fi.

This plan verifies the working crow machine. Developer setup is out of scope.

## 2. How to Use This Plan
Run tests in this order: TP-01 through TP-18, then TP-21 through TP-26, then AT-1 through AT-4, then TP-19 and TP-20. Earlier tests should pass before later layers are treated as ready. Bench tests come first; the outdoor or field-like session is last.

Each test includes:
- **Description**: what the test checks
- **Test level**: Unit, Integration, System, or Acceptance
- **Verification approach**: Inspection, Demonstration, Test, or Analysis
- **Reqs**: the requirement IDs covered
- **Prerequisites**: what must already exist before the test is valid
- **Steps**: how to execute the test
- **Pass criteria**: what counts as success

**TP-xx** tests are the baseline verification items defined at project start. **AT-xx** ad-hoc tests are added during development; see [§7 Ad-hoc tests](#7-ad-hoc-tests-at-xx).

The machine under test is the assembled prototype: 3D-printed enclosure, ~5-inch display, arcade button, four food hoppers, servo opening/dispense, camera, microphone, speaker and amplifier, and battery. Keyboard, mouse, OS install, soldering, SD-card flashing, and other bring-up chores are not tests in this plan. App, multi-camera, and PCB tests are not MVP tests.

For win-detection and stock tests, a bench helper that can set `win_rate`, `total_reward_cutoff`, `roll_limit`, or force a known 3x3 result is allowed. The crow-facing display, button, highlight, and dispense path must still be the production path.

## 3. System Definitions
- **Crow machine**: the assembled outdoor prototype a crow operates. It is not the developer workstation.
- **Slot app**: the on-machine program that shows the display, reads the arcade button, runs rounds, tracks stock, and drives dispense.
- **Round**: one button-started spin of the 3x3 grid, followed by win or lose handling, then return to idle or stopped.
- **Grid**: 3 columns by 3 rows. Each column animates as a vertical reel. Symbols represent the four foods: peanuts, blueberries, grapes, mealworms.
- **Win**: three matching symbols straight across a row or straight down a column. Diagonals never win.
- **Serving**: one dispensed food award for one winning line. A multi-line win can award more than one serving, including two different foods.
- **Stock**: remaining servings per food, starting at 5. Counted in software from successful dispenses.
- **`win_rate`**: editable setting that controls how often a spin produces at least one winning line. Default is 75.
- **`roll_limit`**: editable setting for the number of rolls in a session. It is 10 for now; tests that need more rounds set a higher bench value.
- **`total_reward_cutoff`**: editable setting that caps how many servings the machine may dispense in a session. It is 40, the full stock; tests set an explicit bench value.
- **Stopped / out-of-food**: the machine will not spin or dispense. Idle already shows this state; a later button press repeats or emphasizes the crow-readable out-of-food visual.
- **Opening**: the crow-usable enclosure opening through which food is presented, driven by the servo path.
- **Live view**: Flask camera stream reachable from a phone browser on the same local Wi-Fi or Pi hotspot, with microphone audio synchronized to the video. No cloud and no custom phone app for MVP.
- **Audio cues**: speaker sounds for spin, column stop, winning line, lose, reward drop, busy lock, out-of-food, start, roll count, and end.
- **Idle columns**: the 3x3 columns stay stationary while no round is playing.
- **Session**: one continuous powered run of the machine while it is switched on, from power-on until the operator switches it off or the battery ends.

## 4. Evidence Recording
Record execution results in a separate verification matrix or spreadsheet. Acceptable evidence includes:
- photos of the assembled machine, enclosure opening, display states, and food presented at the opening
- short videos of a round: button press, vertical spin, win highlight, dispense, lose, and out-of-food
- screenshots or photos of the phone live camera view, plus a short recording that shows mic audio in sync with the video
- short videos of audio cues: spin, column stop, win, lose, drop, busy, out-of-food, start, roll count, and end
- config captures showing `win_rate` and `total_reward_cutoff` before and after an edit
- stock and total-reward counts after dispenses
- power notes: battery-only run, display model once chosen, measured runtime
- outdoor or field-like session notes: location, weather, shade, and whether the machine stayed on

Do not treat developer-console bring-up logs as the primary evidence for crow-facing behavior. A local event log (R-8.12) may support a result when it exists; the display, opening, and phone view remain the crow-machine evidence.

## 5. Test Levels
- **Unit**: individual module or function in isolation
- **Integration**: two or more components interacting
- **System**: full subsystem behavior in one environment
- **Acceptance**: end-to-end validation against crow-facing goals

## 6. Verification Approaches
- **Inspection**: visual/structural verification
- **Demonstration**: observed runtime behavior
- **Test**: instrumented execution with measurable pass/fail criteria
- **Analysis**: reasoning over collected data or outputs

## 7. Ad-hoc tests (AT-xx)

**TP-xx** tests were written when the test plan was first defined. Their numbers stay fixed so prerequisites, the test matrix, and cross-references do not change when new verification is added later.

**AT-xx** (**A**d-hoc **T**est) is the ID pattern for tests added **during the project** as gaps or risks show up. Use **`AT-{n}`** (for example **AT-1**, **AT-2**). An AT test can use any **test level** in §5. The prefix only marks *when* the test entered the plan.

Each AT uses the same fields as TP tests (**Description**, **Test level**, **Verification approach**, **Reqs**, **Prerequisites**, **Steps**, **Pass criteria**). Record evidence in the verification matrix like any other test.

AT-1 to AT-4 cover behavior added while trying the mock machine; they follow TP-26. Do not add AT tests for keyboard/mouse, OS install, soldering, SD-card flashing, or other bring-up chores.

---

# MVP machine tests

*Tests: TP-01 to TP-26*

## Boot and crow-facing controls

### TP-01: Boot into slot app and idle display
- **Description**: Verifies that switching the assembled machine on brings up the slot app and a crow-visible idle display, with no developer peripherals attached.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: M-1.12, M-5.10, C-1.11, C-1.13, R-8.11
- **Prerequisites**
  - Assembled prototype can be powered from its battery path.
  - Slot app is installed on the machine.
- **Steps**
  1. Confirm no keyboard or mouse is attached to the machine.
  2. Switch the machine on from its normal power switch or battery path.
  3. Wait for the display to settle without operator login or manual app launch.
  4. Observe the idle screen.
- **Pass criteria**
  - The machine powers on from the portable battery path.
  - The slot app starts on its own and the display shows the idle state.
  - The machine remains on after boot.

### TP-02: Arcade button starts a round
- **Description**: Verifies that a press of the large arcade button starts a round when the machine is in stock and under the total reward cutoff.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-1.11, M-2.10
- **Prerequisites**
  - TP-01 passed.
  - All four foods have remaining stock. Total rewards are below `total_reward_cutoff`.
- **Steps**
  1. Confirm the display is idle.
  2. Press the arcade button once.
  3. Observe whether a round starts.
- **Pass criteria**
  - One button press starts one round.
  - The display leaves idle and begins the spin.

### TP-03: Display shows idle, spin, win, lose, and out-of-food
- **Description**: Verifies that the display can present each required crow-visible state.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: M-1.12, M-3.14, R-8.16
- **Prerequisites**
  - TP-01 passed.
  - A win, a lose, and a stopped/out-of-food condition can each be produced on the bench.
- **Steps**
  1. Photograph or record the idle display.
  2. Start a round and record the spinning display.
  3. Produce a win and record the win display.
  4. Produce a lose and record the lose display.
  5. Put the machine in the stopped state and record the out-of-food display, including the visual after a later button press.
- **Pass criteria**
  - Idle, spin, win, lose, and out-of-food are each visible on the machine display.
  - The five states are distinguishable from one another.

### TP-04: 3x3 columns spin vertically
- **Description**: Verifies that the slot display is a 3x3 grid and that each column spins as a vertical reel.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-2.11, M-1.12, R-2.20
- **Prerequisites**
  - TP-02 passed.
- **Steps**
  1. Start a round from idle.
  2. Watch the spin on the display.
  3. Confirm the settled result is a 3x3 grid of food symbols.
- **Pass criteria**
  - The play grid is 3 columns by 3 rows.
  - Each column animates vertically during the spin.
  - The settled grid shows symbols for the four foods.

## Slot rules

### TP-05: Row win detected; diagonal is not a win
- **Description**: Verifies that three matching symbols in a row count as a win, and that three matching symbols on a diagonal do not.
- **Test level**: Integration
- **Verification approach**: Test
- **Reqs**: M-2.12, M-2.15
- **Prerequisites**
  - TP-04 passed.
  - Bench helper can force a known settled grid, or enough observed rounds can be collected to include both cases.
- **Steps**
  1. Produce a settled grid with three matching symbols in row 1, then row 2, then row 3, with no other winning line required.
  2. For each row, observe whether the machine treats the round as a win and highlights that row.
  3. Produce a settled grid with three matching symbols on a diagonal and no matching row or column.
  4. Observe whether the machine treats that round as a lose.
- **Pass criteria**
  - Each of the three rows is detected as a win when it holds three matching symbols.
  - A diagonal-only match is not a win, is not highlighted as a win, and does not dispense.

### TP-06: Column win detected
- **Description**: Verifies that three matching symbols straight down a column count as a win.
- **Test level**: Integration
- **Verification approach**: Test
- **Reqs**: M-2.12, M-2.15
- **Prerequisites**
  - TP-04 passed.
  - Bench helper can force a known settled grid, or enough observed rounds can be collected to include each column.
- **Steps**
  1. Produce a settled grid with three matching symbols in column 1, then column 2, then column 3.
  2. For each column, observe whether the machine treats the round as a win and highlights that column.
- **Pass criteria**
  - Each of the three columns is detected as a win when it holds three matching symbols.
  - The matching food for that column is the food awarded for the line.

### TP-07: `win_rate` is editable and changes observed win frequency
- **Description**: Verifies that `win_rate` can be edited and that a bench sample of rounds follows the new setting.
- **Test level**: System
- **Verification approach**: Analysis
- **Reqs**: M-2.13, R-2.22, R-8.15
- **Prerequisites**
  - TP-02 passed.
  - Stock and `total_reward_cutoff` are high enough that the sample is not stopped early. Restock between samples if needed.
- **Steps**
  1. Record the current `win_rate` value.
  2. Set `win_rate` to 0. Run 10 rounds. Count wins.
  3. Set `win_rate` to 100. Run 10 rounds. Count wins.
  4. Restore the operating `win_rate` of 75.
- **Pass criteria**
  - `win_rate` can be changed without rewriting the slot app.
  - At `win_rate` 0, the 10-round sample produces no winning lines.
  - At `win_rate` 100, the 10-round sample produces at least one winning line on every round.
  - The before and after values are recorded.

### TP-08: Multi-line and multi-food win in one spin
- **Description**: Verifies that one spin can contain more than one winning line and can award more than one food.
- **Test level**: Integration
- **Verification approach**: Test
- **Reqs**: M-2.14, M-3.10, M-2.15, R-2.21, R-3.21
- **Prerequisites**
  - TP-05 and TP-06 passed.
  - At least two foods have remaining stock.
  - Bench helper can force a grid with two winning lines of different foods, or such a grid can be observed.
- **Steps**
  1. Produce a settled grid with two winning lines of two different foods, for example a peanut row and a grape column.
  2. Observe both highlights.
  3. Observe the foods presented at the opening.
  4. Record stock for both foods and the session total rewards.
- **Pass criteria**
  - Both winning lines are highlighted.
  - Both matched foods are dispensed.
  - Each awarded food's stock decreases by the number of servings of that food.
  - Session total rewards increase by the number of servings dispensed, which is greater than 1.

### TP-09: Winning cells outlined with a continuous rectangle
- **Description**: Verifies that each winning line is shown by a continuous rectangle around those three cells.
- **Test level**: Integration
- **Verification approach**: Inspection
- **Reqs**: M-2.15, M-1.12
- **Prerequisites**
  - TP-05 or TP-06 passed.
- **Steps**
  1. Produce a single-line win and photograph the settled win display.
  2. Produce a two-line win and photograph the settled win display.
  3. Inspect whether each winning line is enclosed by one continuous rectangle.
- **Pass criteria**
  - Each winning line of three cells is outlined by a continuous rectangle.
  - Non-winning cells are not enclosed as if they were part of that win.
  - On a multi-line win, each winning line has its own continuous rectangle.

## Food, stock, and dispense

### TP-10: Win dispenses the matching food through the servo opening
- **Description**: Verifies that a win presents the matching food at the crow-usable opening using the servo dispense path.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: M-3.15, M-1.10, M-3.10, C-1.12, R-2.21, R-3.24
- **Prerequisites**
  - TP-05 or TP-06 passed.
  - Hoppers are loaded with the four foods.
  - The owned LFD-01M, or additional servos if a later design added them, is installed on the machine.
- **Steps**
  1. Load peanuts, blueberries, grapes, and mealworms.
  2. Produce a win for one food.
  3. Watch the opening and the food presented.
  4. Repeat until each of the four foods has been awarded at least once, restocking as needed.
- **Pass criteria**
  - The opening moves under servo control and presents food a crow can take.
  - The food presented matches the winning symbol.
  - Each of the four foods can be awarded this way.

### TP-11: Lose does not dispense
- **Description**: Verifies that a losing spin does not present food and does not decrement stock.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-2.12, M-3.15, M-3.11
- **Prerequisites**
  - TP-10 passed.
  - Current stock and total rewards are recorded.
- **Steps**
  1. Record stock for all four foods and the session total rewards.
  2. Produce a lose, including a diagonal-only match if available.
  3. Watch the opening through the end of the round.
  4. Record stock and total rewards again.
- **Pass criteria**
  - The display shows the lose state.
  - No food is presented.
  - Stock and total rewards are unchanged.

### TP-12: Each food can be awarded 10 times; stock decrements
- **Description**: Verifies that each food starts with 10 servings and that the same food can be awarded 10 times in a row, with stock decreasing after each successful dispense.
- **Test level**: System
- **Verification approach**: Test
- **Reqs**: M-3.11, M-3.10, M-3.15, R-3.20
- **Prerequisites**
  - TP-10 passed.
  - `total_reward_cutoff` and `roll_limit` are set high enough that 10 servings of one food will not hit either. Use at least 11 for both, and run one food at a time in a fresh session.
- **Steps**
  1. Restock all four foods to 10 servings each. Start a fresh session total of 0.
  2. Award the same food 10 times in a row. After each award, record remaining stock for that food and the food presented.
  3. Repeat for each of the other three foods in a fresh restock, or continue only if the cutoff still allows it.
- **Pass criteria**
  - Each food can be dispensed 10 times from a full hopper.
  - After each successful dispense of a food, that food's remaining stock decreases by 1, ending at 0 after the tenth serving.
  - The tenth serving of a food is still presented.

### TP-13: Empty food leaves the reels; later press after the stop shows out-of-food
- **Description**: Verifies that a food that reaches 0 no longer appears on the reels, that spins and dispenses stop when fewer than two foods remain, and that a later button press shows the crow-readable out-of-food visual without spinning or dispensing.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: M-3.12, M-3.14, M-1.12, M-6.16, R-3.23
- **Prerequisites**
  - TP-12 passed, or one food has been driven to 0 remaining servings.
  - Other foods may still have stock.
  - `total_reward_cutoff` and `roll_limit` are set high enough that neither is reached during this test.
- **Steps**
  1. Drive one food to 0 remaining servings.
  2. Run at least 5 more rounds and watch which foods roll past and land.
  3. Drive foods to 0 until only one still has stock, then observe the stopped display.
  4. Press the arcade button.
  5. Watch the display, listen for the out-of-food sound, and watch the opening.
  6. Press the button again.
- **Pass criteria**
  - With one food at 0, the machine still spins and the empty food never lands or rolls past, apart from symbols already on screen rolling away.
  - No win needs more servings of a food than are left.
  - After fewer than two foods remain, the machine does not start another spin.
  - A later button press shows the out-of-food visual and plays the distinct out-of-food sound.
  - The later press does not spin and does not dispense.
  - Remaining stock of the other foods is unchanged by those later presses.

### TP-14: `total_reward_cutoff` stops the machine while food remains
- **Description**: Verifies that `total_reward_cutoff` is editable and that reaching it stops further spins and dispenses even if every food still has stock.
- **Test level**: System
- **Verification approach**: Test
- **Reqs**: M-3.13, M-3.14, R-3.22, R-8.15
- **Prerequisites**
  - TP-10 passed.
  - All four foods have remaining stock.
- **Steps**
  1. Restock all foods. Set `total_reward_cutoff` to 2. Start a fresh session total of 0.
  2. Produce wins until 2 servings have been dispensed.
  3. Confirm every food still has remaining stock.
  4. Observe the stopped display.
  5. Press the arcade button and watch the display and opening.
  6. Change `total_reward_cutoff` to a different value and record that the setting took effect for a later session.
- **Pass criteria**
  - `total_reward_cutoff` can be changed without rewriting the slot app.
  - After 2 dispensed servings, the machine stops even though food remains.
  - A later button press shows the out-of-food visual and does not spin or dispense.
  - A later session can use a different cutoff value.

### TP-15: Presses locked during a round; busy sound plays
- **Description**: Verifies that extra arcade-button presses during a spin or dispense do not start a second round or a second dispense, and that each extra press plays the unique busy sound.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-2.10, M-1.11, M-6.15, R-8.14
- **Prerequisites**
  - TP-02 and TP-10 passed.
  - Machine is in stock and under cutoff.
- **Steps**
  1. Press the arcade button once to start a round.
  2. During the spin, press the button several more times.
  3. If the round is a win, press the button again during highlight and dispense.
  4. After the machine returns to idle, press once more.
- **Pass criteria**
  - Extra presses during the round do not start another spin.
  - Each extra press during the round plays the busy sound, distinct from out-of-food and roll sounds.
  - A win still dispenses only the servings for that round.
  - After the machine is idle again, a new press starts a new round.

## Camera, power, enclosure, and field

### TP-16: Phone live camera view on the same Wi-Fi
- **Description**: Verifies that a phone on the same local Wi-Fi or Pi hotspot can watch the machine camera live, with microphone audio synchronized to the video.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: M-4.10, M-4.11, C-1.12, R-7.11, R-7.13, R-8.13, R-8.18
- **Prerequisites**
  - Camera is mounted on the machine and aimed at the crow-facing play area.
  - Microphone is mounted near the outer crow-facing edge.
  - Machine and phone share the same local Wi-Fi or the Pi hotspot.
- **Steps**
  1. Power the machine on battery.
  2. Join the phone to the same Wi-Fi or hotspot as the machine.
  3. Open the Flask live view in the phone browser.
  4. Move a hand or the arcade button in front of the camera and watch the phone.
  5. Make a distinct sound near the microphone, such as a clap or spoken word, and watch/listen on the phone.
- **Pass criteria**
  - The phone shows a live camera image of the machine view.
  - Motion in front of the camera appears on the phone without a custom phone app and without a cloud service.
  - The distinct sound is heard on the phone in sync with the live video.
  - The view remains available while the slot app is running.

### TP-17: Battery-powered continuous run while switched on
- **Description**: Verifies that the portable rechargeable machine stays on continuously while switched on, using battery power only.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: C-1.11, C-1.12, M-1.13, M-5.10, R-6.15, R-6.16, R-6.18
- **Prerequisites**
  - TP-01 passed.
  - Machine is powered from the portable rechargeable battery. Wall power is not used for the machine itself.
- **Steps**
  1. Charge the battery, then disconnect external charge if the run is battery-only.
  2. Switch the machine on and confirm idle.
  3. Leave the machine switched on. Run several rounds, including at least one win and one lose.
  4. Confirm the display, button, camera live view, microphone audio, speaker cues, and dispense path still work at the end of the run.
  5. Switch the machine off, then on again, and confirm it returns to idle.
- **Pass criteria**
  - The machine runs from the portable rechargeable battery.
  - Button LED power comes from the separate 5V rail, not the Pi power pins, and LED ground is common with Pi ground.
  - It stays on continuously while switched on, including across several rounds.
  - It does not need a keyboard, mouse, or wall-powered developer setup to remain the crow machine.
  - After switch-off and switch-on, it boots back to idle.

### TP-18: 3D-printed enclosure and usable opening
- **Description**: Verifies that the assembled prototype uses a user-built 3D-printed enclosure with a crow-usable opening, enclosed wiring, and no obvious pinch hazards on the finished machine.
- **Test level**: Acceptance
- **Verification approach**: Inspection
- **Reqs**: C-1.14, C-1.15, C-1.13, M-1.10, M-1.11, M-1.14, M-6.17
- **Prerequisites**
  - Enclosure is printed, assembled, and fitted with the display, arcade button, hoppers, servo opening, camera, and electronics.
- **Steps**
  1. Inspect the enclosure: printed parts, fasteners, and overall assembly.
  2. Inspect the opening at rest and after a win dispense.
  3. Inspect the arcade button: a crow-scale press target, reachable from outside.
  4. Inspect for exposed dangerous wiring and pinch points a crow could reach.
  5. Confirm prototype electronics are modules and breadboard, not a custom PCB.
  6. Confirm the display is about 5 inches, and that the microphone and speaker sit near the outer crow-facing edge.
- **Pass criteria**
  - The enclosure is 3D-printed and assembled as the prototype body.
  - The opening can present food and can be used from the crow side.
  - The arcade button is reachable and pressable from outside the enclosure.
  - The display is about 5 inches.
  - Microphone and speaker are near the outer crow-facing edge.
  - Wiring is enclosed. No exposed dangerous conductors or obvious pinch hazards remain on the finished prototype.
  - MVP electronics are modules/breadboard.

### TP-19: Integrated outdoor or field-like session
- **Description**: Verifies an end-to-end crow-machine session in an outdoor or field-like setting: battery power, button, slot, highlight, dispense, camera live view, and continuous on-time.
- **Test level**: Acceptance
- **Verification approach**: Demonstration
- **Reqs**: C-1.10, C-1.11, C-1.15, M-1.10, M-1.11, M-1.12, M-1.13, M-1.14, M-2.10, M-3.15, M-4.10, M-4.11, M-5.10, M-6.10, R-1.20, R-7.12
- **Prerequisites**
  - TP-01 through TP-18, TP-21 through TP-26, and AT-1 through AT-4 passed, except TP-20 if the display watts are not yet measured.
  - Foods loaded. Machine charged. Phone ready on the same Wi-Fi.
  - Daytime, fair-weather placement. Shade is allowed. Camera dry-use range is 0–50°C.
- **Steps**
  1. Place the machine outdoors or in a field-like outdoor stand-in. Power it from the battery only.
  2. Confirm boot to idle with no keyboard or mouse attached.
  3. Open the Flask live view in the phone browser.
  4. Press the arcade button and complete at least one win round and one lose round.
  5. Confirm the win highlight, matching food at the opening, audio cues, and that a lose does not dispense.
  6. Leave the machine switched on for the rest of the session and confirm it stays on.
- **Pass criteria**
  - The session runs outdoors or in a field-like outdoor setting on battery power.
  - A button press starts a round; the ~5-inch display shows spin and the win or lose result.
  - Audio cues play for spin, column stop, and win or lose handling.
  - A win highlights the line and dispenses matching food at the opening.
  - The phone live view with synced microphone audio works during the session.
  - The machine stays on while switched on for the session.

### TP-20: Runtime and power check after the display is chosen
- **Description**: Verifies measured always-on runtime and power after the ~5-inch display model is chosen. Exact model, nits, and watts stay open until that choice; this test records the result rather than assuming a panel.
- **Test level**: System
- **Verification approach**: Analysis
- **Reqs**: C-1.11, C-1.12, M-1.13, M-1.14, M-5.10, R-1.21, R-5.20, R-6.12, R-6.13, R-6.15, R-6.16
- **Prerequisites**
  - Display model is chosen and installed on the machine.
  - Owned Paopaoyu P5 98Wh bank is the power source under test.
  - TP-17 passed on the chosen display.
- **Steps**
  1. Record the chosen display model, and its stated or measured watts if known.
  2. Charge the battery fully. Power the machine from the battery only, with the slot app, camera, microphone, audio, Wi-Fi, and ~5-inch display running.
  3. Leave the machine switched on. Run occasional rounds so the session is a realistic always-on load, not a dark idle-only bench.
  4. Record start time, end time, and whether the machine browned out, rebooted, or stayed on.
  5. If the bank cannot run the display and Pi together, record that result. Do not treat a later replacement bank as already proven.
- **Pass criteria**
  - Display model and measured or stated load are recorded.
  - Continuous on-time on the battery is recorded in hours.
  - The machine stays on while switched on for the measured interval, or the failure mode is recorded if the first bank cannot carry the chosen display.
  - Keyboard and mouse are not part of the measured field load. Audio and the microphone are part of the MVP field load.

### TP-21: ~5-inch display is installed and readable at the machine
- **Description**: Verifies that the MVP display is about 5 inches, HDMI-driven, and shows the crow-facing states.
- **Test level**: Inspection
- **Verification approach**: Inspection
- **Reqs**: M-1.12, M-1.14, R-1.21, R-6.13
- **Prerequisites**
  - TP-01 passed.
  - ~5-inch display is mounted on the machine.
- **Steps**
  1. Measure or record the display diagonal.
  2. Confirm the Pi drives it over HDMI.
  3. Show idle on the display.
- **Pass criteria**
  - Display size is about 5 inches.
  - The slot app is visible on that display.

### TP-22: Idle columns stay stationary
- **Description**: Verifies that the 3x3 columns stay still while no round is playing.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-2.16, M-1.12
- **Prerequisites**
  - TP-01 passed.
- **Steps**
  1. Leave the machine idle for at least 30 seconds.
  2. Watch the 3x3 grid.
- **Pass criteria**
  - Columns do not spin while idle.

### TP-23: Spin and column-stop audio cues
- **Description**: Verifies that a spin sound plays while columns rotate and a sound plays when each column stops.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-6.10, M-6.11, M-6.12, R-8.17, R-9.10
- **Prerequisites**
  - TP-02 and TP-04 passed.
  - Speaker and amplifier are installed.
- **Steps**
  1. Start a round.
  2. Listen during the spin.
  3. Listen as each column stops.
- **Pass criteria**
  - A spin sound plays while columns rotate.
  - A stop sound plays when a column stops.

### TP-24: Win-line and reward-drop audio cues
- **Description**: Verifies that a sound plays for each winning line and a sound plays when rewards drop.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-6.13, M-6.14, M-2.14, R-8.17
- **Prerequisites**
  - TP-08 and TP-10 passed.
- **Steps**
  1. Produce a single-line win and listen.
  2. Produce a two-line win and listen.
- **Pass criteria**
  - Each winning line has its own win sound.
  - A drop sound plays when rewards are presented.

### TP-25: Microphone and speaker placement
- **Description**: Verifies that the microphone and speaker are near the outer crow-facing edge.
- **Test level**: Inspection
- **Verification approach**: Inspection
- **Reqs**: M-6.17, M-4.11
- **Prerequisites**
  - Enclosure is assembled with mic and speaker.
- **Steps**
  1. Inspect mic and speaker location relative to the crow-facing face.
- **Pass criteria**
  - Both sit near the outer crow-facing edge, not buried deep inside the plastic.

### TP-26: Out-of-food sound is distinct
- **Description**: Verifies that the out-of-food sound is distinct from spin, win, drop, and busy sounds.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-6.16, M-3.14
- **Prerequisites**
  - TP-13 and TP-15 passed.
- **Steps**
  1. Play or trigger spin, win, drop, busy, and out-of-food sounds.
  2. Compare them by ear.
- **Pass criteria**
  - Out-of-food sound is distinguishable from the other MVP cues.

---

# MVP ad-hoc tests

*Tests: AT-1 to AT-4*

### AT-1: Rolls left are shown and counted before each roll
- **Description**: Verifies that the machine shows the rolls left, counts them out before each roll, and stops at `roll_limit`.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: M-2.17, M-2.18, M-6.20, R-8.14, R-8.15
- **Prerequisites**
  - TP-02 passed.
  - Stock and `total_reward_cutoff` are high enough that neither ends the session first.
- **Steps**
  1. Set `roll_limit` to 3 and boot the machine.
  2. Watch and listen to the count, and press the button during it.
  3. Play all 3 rolls, watching the rolls-left display and the count after each.
  4. Press the button after the last roll.
- **Pass criteria**
  - The rolls left are visible while idle and while spinning.
  - The count shows one coin and plays one sound per roll left before each roll is allowed.
  - A press during the count starts nothing and makes no sound, and the event log records it.
  - After 3 rolls, a press does not spin or dispense.

### AT-2: Start and end animations play with synced sound
- **Description**: Verifies that boot and the end of a session each have their own animation and sound.
- **Test level**: System
- **Verification approach**: Demonstration
- **Reqs**: M-1.15, M-1.16, M-6.19
- **Prerequisites**
  - TP-01 and AT-1 passed.
  - Speaker and amplifier are installed.
- **Steps**
  1. Boot the machine and record video with sound.
  2. Play until the last roll is used, and record the ending.
  3. In a new session, set `total_reward_cutoff` to 1, win once, and record the ending.
- **Pass criteria**
  - The start animation and sound play once on boot, before the first roll is allowed.
  - The end animation and sound play after the result of the last roll, and when the cutoff ends the session early.
  - Each food and shutter movement lines up with its sound.
  - The start and end sounds are distinct from each other and from the other cues.

### AT-3: Win and loss are easy to tell apart
- **Description**: Verifies the win squares, the red X, the lose sound, and a pace that can be followed.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-1.17, M-1.18, M-2.15, M-2.19, M-6.13, M-6.18
- **Prerequisites**
  - TP-05 and TP-08 passed.
- **Steps**
  1. Produce a single-line win, a two-line win, and a loss.
  2. Record each from button press to the end of the result.
- **Pass criteria**
  - Each reel speeds up and slows to a stop without a jump.
  - The winning lines are outlined before the squares appear, each in its own color.
  - One large square per winning line shows the food won on a darkened screen.
  - A loss shows a large red X on a darkened screen and plays a sound distinct from the win sound.

### AT-4: Operator can mute the game sounds
- **Description**: Verifies that the mute setting silences the game without changing play.
- **Test level**: Integration
- **Verification approach**: Demonstration
- **Reqs**: M-6.21
- **Prerequisites**
  - TP-23 passed.
- **Steps**
  1. Set `mute` to true and boot the machine.
  2. Play one win and one loss.
  3. Set `mute` to false, reboot, and play again.
- **Pass criteria**
  - No game sound plays while muted, and rounds run normally.
  - Sounds return when mute is off.

---

## Requirement coverage

| Req | Tests |
|-----|--------|
| C-1.10 | TP-19 |
| C-1.11 | TP-01, TP-17, TP-19, TP-20 |
| C-1.12 | TP-10, TP-16, TP-17, TP-20 |
| C-1.13 | TP-01, TP-18 |
| C-1.14 | TP-18 |
| C-1.15 | TP-18, TP-19 |
| M-1.10 | TP-10, TP-18, TP-19 |
| M-1.11 | TP-02, TP-15, TP-18, TP-19 |
| M-1.12 | TP-01, TP-03, TP-04, TP-09, TP-13, TP-19 |
| M-1.13 | TP-17, TP-19, TP-20 |
| M-1.14 | TP-18, TP-19, TP-20, TP-21 |
| M-1.15 | AT-2 |
| M-1.16 | AT-2 |
| M-1.17 | AT-3 |
| M-1.18 | AT-3 |
| M-2.10 | TP-02, TP-15, TP-19 |
| M-2.11 | TP-04 |
| M-2.12 | TP-05, TP-06, TP-11 |
| M-2.13 | TP-07 |
| M-2.14 | TP-08, TP-24 |
| M-2.15 | TP-05, TP-06, TP-08, TP-09, AT-3 |
| M-2.16 | TP-22 |
| M-2.17 | AT-1 |
| M-2.18 | AT-1 |
| M-2.19 | AT-3 |
| M-3.10 | TP-08, TP-10, TP-12 |
| M-3.11 | TP-11, TP-12 |
| M-3.12 | TP-13 |
| M-3.13 | TP-14 |
| M-3.14 | TP-03, TP-13, TP-14, TP-26 |
| M-3.15 | TP-10, TP-11, TP-12, TP-19 |
| M-4.10 | TP-16, TP-19 |
| M-4.11 | TP-16, TP-19, TP-25 |
| M-5.10 | TP-01, TP-17, TP-19, TP-20 |
| M-6.10 | TP-19, TP-23 |
| M-6.11 | TP-23 |
| M-6.12 | TP-23 |
| M-6.13 | TP-24, AT-3 |
| M-6.14 | TP-24 |
| M-6.15 | TP-15 |
| M-6.16 | TP-13, TP-26 |
| M-6.17 | TP-18, TP-25 |
| M-6.18 | AT-3 |
| M-6.19 | AT-2 |
| M-6.20 | AT-1 |
| M-6.21 | AT-4 |
| R-1.20 | TP-19 |
| R-1.21 | TP-20, TP-21 |
| R-2.20 | TP-04 |
| R-2.21 | TP-08, TP-10 |
| R-2.22 | TP-07 |
| R-3.20 | TP-12 |
| R-3.21 | TP-08 |
| R-3.22 | TP-14 |
| R-3.23 | TP-13 |
| R-3.24 | TP-10 |
| R-5.20 | TP-20 |
| R-6.12 | TP-20 |
| R-6.13 | TP-20, TP-21 |
| R-6.15 | TP-17, TP-20 |
| R-6.16 | TP-17, TP-20 |
| R-6.18 | TP-17 |
| R-7.11 | TP-16 |
| R-7.12 | TP-19 |
| R-7.13 | TP-16 |
| R-8.11 | TP-01 |
| R-8.12 | Evidence Recording, when the local event log exists |
| R-8.13 | TP-16 |
| R-8.18 | TP-16 |
| R-8.14 | TP-15, AT-1 |
| R-8.15 | TP-07, TP-14, AT-1 |
| R-8.16 | TP-03 |
| R-8.17 | TP-23, TP-24 |
| R-9.10 | TP-23 |
| R-9.11 | TP-16 |
| R-9.12 | none; custom PCB is later work and is not an MVP test |
| R-10.10–R-10.25 | none; later full-design work is not an MVP test |
