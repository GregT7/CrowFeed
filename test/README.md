# CrowFeed incremental tests

Run these from the repository root, in this order. Each script prints `PASS` or `FAIL` and exits non-zero on failure. Later layers assume earlier ones already passed.

Windows bench tests use the mock hardware in `test/mocks/`, which `--mock` runs also use. `11_pi_smoke.py` is Pi-only and skips automatically on other machines.

## Order

0. `python test/00_structure.py` — slot rules, live view, Pi devices and mocks stay separate
1. `python test/01_config.py` — load and edit `win_rate` and `total_reward_cutoff`
2. `python test/02_slot_engine.py` — row/column wins, diagonal lose, multi-line, win_rate 0/100
3. `python test/03_stock.py` — servings per food, empty foods dropped, stop below two foods, cutoff stop
4. `python test/04_round.py` — idle lock, busy press, stopped press, win/lose rounds
5. `python test/05_event_log.py` — JSONL fields for rounds and locked/stopped presses
6. `python test/06_display.py` — idle/spin/win/lose/out-of-food frames and win rectangles
7. `python test/07_audio.py` — distinct cue files and mock playback
8. `python test/08_button_servo.py` — mock button debounce and mock dispense
9. `python test/09_flask.py` — live-view page, video stream, audio stream
10. `python test/10_full_mock_session.py` — end-to-end mock session: win, lose, busy lock, stop
11. `python test/11_pi_smoke.py` — Pi hardware smoke; prints skip and exits 0 off-Pi

## Full mock suite

```powershell
python test/run_all.py
```

`run_all.py` executes tests 00-10 in order and stops at the first failure. It does not run the Pi smoke test.

Install Windows/dev dependencies first:

```powershell
python -m pip install -r requirements.txt
```
