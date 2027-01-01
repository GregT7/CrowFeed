# CrowFeed incremental tests

Run these from the repository root, in this order. Each script prints `PASS` or `FAIL` and exits non-zero on failure. Later layers assume earlier ones already passed.

Windows bench tests use the mock hardware in `test/mocks/`, which `--mock` runs also use. `11_pi_smoke.py` and `12_pi_parts.py` are Pi-only and skip automatically on other machines. `12_pi_parts.py --mock` dry-runs the part checker on this PC.

## Order

0. `python test/00_structure.py` — slot rules, live view, Pi devices and mocks stay separate
1. `python test/01_config.py` — load and edit `win_rate` and `total_reward_cutoff` in SQLite
2. `python test/02_slot_engine.py` — row/column wins, diagonal lose, multi-line, win_rate 0/100
3. `python test/03_stock.py` — servings per food, empty foods dropped, stop when no foods remain, cutoff stop
4. `python test/04_round.py` — idle lock, busy press, stopped press, win/lose rounds
5. `python test/05_event_log.py` — JSONL fields for rounds and locked/stopped presses
6. `python test/06_display.py` — idle/spin/win/lose/out-of-food frames and win rectangles
7. `python test/07_audio.py` — distinct cue files and mock playback
8. `python test/08_button_servo.py` — mock button debounce and mock dispense
9. `python test/09_flask.py` — live-view page, video stream, audio stream, camera list, and a live server bind that does not wait on reverse DNS
10. `python test/10_full_mock_session.py` — end-to-end mock session: win, lose, busy lock, stop
11. `python test/11_pi_smoke.py` — Pi hardware smoke; prints skip and exits 0 off-Pi. Opens every device together. Does not move the servo or wait for a button press.
12. `python test/12_pi_parts.py` — interactive Pi part checker; one device at a time, including servo motion and a wait for a button press. The mic check records a clip and plays it back. Prints skip and exits 0 off-Pi. Use `--part display|speaker|button|camera|mic|servo` to retest one part. On this PC: `python test/12_pi_parts.py --mock --yes`.
13. `python test/13_recordings.py` — record start/stop, folder list, rename, fetch, preview, and playback
14. `python test/13_sqlite_logs.py` — SQLite events, JSONL still written, `/logs` filters and stats
15. `python test/13_health.py` — `GET /health` stays the live-view probe; `GET /health/parts` reports display, speaker, button, camera, mic, servo, and Pi.
16. `python test/13_settings.py` — the machine reads and writes operator settings over HTTP
17. `python test/13_wifi_ssh.py` — mock hotspot store and operator-only SSH status; responses never include the Wi-Fi password or a private key
18. `python test/14_live_logs.py` — mock laptop streams live events, temperature, and free memory
19. `python test/14_health_logs.py` — health checks write part events; `?part=` filters logs
20. `python test/15_desktop.py` — the Pi game finds the desktop, minimizes on a shortcut, and redraws when restored
21. `python test/16_combine.py` — combine a recording's tracks into one MP4 with ffmpeg, on request or after each recording
22. `python test/17_restart.py` — `POST /restart` reopens the game in-process and resumes the saved game state
23. `python test/18_play_settings.py` — sound flags, `spin_ms` 0 pay, `pay_food`, and play flags
24. `python test/19_settings_log.py` — session start and settings save log the settings snapshot
25. `python test/20_feed_now.py` — Feed Now drops a chosen food and logs `feed_now`
26. `python test/21_presets.py` — named presets match saved settings, or mode is custom
27. `python test/22_icon.py` — launcher icons are square and full-bleed
28. `python test/23_realtime_video.py` — live MJPEG arrives at the new camera rate
29. `python test/24_training_screens.py` — Tray and Button Pay show one large food
30. `python test/25_feed_lock.py` — Feed Now stays locked during a drop
31. `python test/26_live_session.py` — `/session` reports session number, time, and Feed Now totals
32. `python test/27_delete_recording.py` — `POST /recordings/delete` removes a finished folder
33. `python test/28_cabinet.py` — wooden pixel-art cabinet, cooler mealworm, darker win fills
34. `python test/29_release_fixes.py` — multi-feed, audio sources, health tests, and quit during a wait

## Full mock suite

```powershell
python test/run_all.py
```

`run_all.py` executes tests 00-10 and the ticket tests in order and stops at the first failure. It does not run the Pi smoke test or the Pi part checker.

Install Windows/dev dependencies first:

```powershell
python -m pip install -r requirements.txt
```
