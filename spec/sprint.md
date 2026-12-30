# Sprints – CrowFeed

Sprint plan for the CrowFeed spec. Tickets map to stories in [`stories.md`](stories.md) and requirements in [`mvs.md`](mvs.md) / [`req.md`](req.md). No ticket is claimed done yet.

MVP sprints finish the crow machine. Later sprints are full-design work and stay out of the MVP finish line.

## Sprint 1 — MVP hardware and enclosure bring-up
Goal: powered prototype with ~5-inch display, button, one CSI camera, audio hardware, mic, and 3D-printed body.

| Ticket | Story | Reqs | Work |
| --- | --- | --- | --- |
| CF-01 | US-M01 | M-1.10, C-1.14 | Print and assemble the prototype enclosure and opening |
| CF-02 | US-M02 | M-1.11 | Mount the arcade button |
| CF-03 | US-M05 | M-1.14, R-6.13 | Fit a ~5-inch HDMI display |
| CF-04 | US-M12 | M-4.10, R-7.10 | Mount Camera Module 3 Wide with the Zero ribbon cable |
| CF-05 | US-M14, US-M19 | M-6.10, M-6.17, R-9.10 | Mount amp, speaker, and mic on the crow-facing edge |
| CF-06 | US-M04 | M-1.13, M-5.10, R-6.15, R-6.18 | Power the machine from the owned 98Wh bank; button LED on the separate 5V rail |

## Sprint 2 — MVP slot, stock, and dispense
Goal: a button press can spin, win or lose, highlight, dispense, and stop on rolls, stock, or cutoff.

| Ticket | Story | Reqs | Work |
| --- | --- | --- | --- |
| CF-07 | US-M06 | M-2.10, M-2.11, M-2.16 | Idle still columns; button starts a vertical 3x3 spin |
| CF-08 | US-M07 | M-2.12, M-2.14, M-2.15 | Row/column wins, multi-food wins, rectangle highlight |
| CF-09 | US-M08 | M-2.13, R-8.15 | Editable `win_rate` |
| CF-10 | US-M09, US-M11 | M-3.10, M-3.11, M-3.15 | Four foods, 10 servings, servo dispense |
| CF-11 | US-M10 | M-3.12, M-3.13, M-3.14 | Empty foods leave the reels; low-stock and cutoff stop with out-of-food visual |
| CF-27 | US-M21 | M-2.17, M-2.18, M-6.20 | Roll limit, rolls-left display, and count before each roll |
| CF-28 | US-M23, US-M06 | M-1.17, M-1.18, M-2.19, M-6.18 | Win squares, red X and lose sound, crow-readable pace |

## Sprint 3 — MVP audio, mic, and live view
Goal: crows hear game state; the phone sees live video with synced mic audio.

| Ticket | Story | Reqs | Work |
| --- | --- | --- | --- |
| CF-12 | US-M15 | M-6.11, M-6.12 | Spin sound and column-stop sounds |
| CF-13 | US-M16 | M-6.13, M-6.14 | Win-line sounds and reward-drop sound |
| CF-14 | US-M17, US-M18 | M-6.15, M-6.16, R-8.14 | Busy lock sound and out-of-food sound |
| CF-29 | US-M22 | M-1.15, M-1.16, M-6.19 | Start and end animations with synced sound |
| CF-30 | US-M24 | M-6.21 | Mute option for the operator |
| CF-15 | US-M12, US-M13 | M-4.10, M-4.11, R-8.13, R-8.18 | Flask phone-browser live view with synced microphone audio |
| CF-16 | US-M03, US-M20 | M-1.12, R-8.11 | Boot to idle display and MVP field session |

## Sprint 4 — Phone app, recording, and cameras
Goal: the Flutter phone app and multi-camera recording. The app is implemented on 1.2.0, including Live, Recordings, Logs, Days, Health, and Settings.

| Ticket | Story | Reqs | Work |
| --- | --- | --- | --- |
| CF-17 | US-L01 | R-10.10 | App live view over Wi-Fi |
| CF-18 | US-L02, US-L03 | R-10.11, R-7.14 | Multi-camera main-view select and record start/stop |
| CF-19 | US-L04, US-L05, US-L06, US-L07 | R-10.12, R-10.13 | Recording folders, rename, sort, previews, syncable speaker audio |
| CF-20 | US-L08, US-L09 | R-10.14, R-10.15 | Settings and optional combined export |
| CF-21 | US-L10, US-L11, US-L12, US-L13 | R-10.16, R-10.17, R-10.18 | Passworded Wi-Fi, SSH key, SQLite, logs, health test |

## Sprint 5 — Later PCB, field hardening, and crow language
Goal: production-leaning hardware and field behavior. Not MVP.

| Ticket | Story | Reqs | Work |
| --- | --- | --- | --- |
| CF-22 | US-L14 | R-10.19, R-9.12 | Custom PCB and forward USB-C charge port |
| CF-23 | US-L15, US-L21 | R-10.20, R-10.23 | Desktop control and operator-only power toggle |
| CF-24 | US-L16, US-L17 | R-10.21 | Carry/shake, incline stability, cleanability |
| CF-25 | US-L18, US-L19, US-L20 | R-10.22, R-10.23 | Sanitize/restock, crow-proof food, safety, Texas heat |
| CF-26 | US-L23, US-L24 | R-10.25 | Reliable button, reliable dispense |
