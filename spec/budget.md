# Budget

Shopping list for the CrowFeed MVP. **Prices are approximate USD from Amazon listings checked 2026-12-28.** Do not rebuy hardware that is already on hand or already bought for this project.

Status values: **on-hand**, **bought**, **buy**, **defer**, **conditional**, **dev-only**.

- **on-hand**: already owned before this CrowFeed shopping, such as the Pi and power bank. These are not part of the ~$250 spend.
- **bought**: purchased for CrowFeed in this shopping pass. Keep the price and Amazon link.

## Already on hand — do not rebuy

These were owned before the CrowFeed parts order.

| Item | What it does | Why needed | Status | Approx USD |
| --- | --- | --- | --- | ---: |
| Raspberry Pi Zero 2 W (headerless) | Runs the slot app, camera, button, servo, audio, mic, and Wi-Fi live view | Compute for the machine | on-hand | $0 |
| Camera Module 3 Wide | Live view of the crow and machine | Phone watch over Wi-Fi; MVP uses this one CSI camera | on-hand | $0 |
| Pi Zero camera cable, 22-pin to 15-pin | Connects Camera Module 3 Wide to Pi Zero | Camera Module 3 Wide does not include the Zero cable | on-hand | $0 |
| microSD card, 32GB+ | Holds Raspberry Pi OS and the app | Pi has no onboard storage | on-hand | $0 |
| USB to micro-USB cable | Feeds 5V from the bank to Pi PWR IN | Pi is powered through micro-USB | on-hand | $0 |
| Hiwonder LFD-01M | One of four hopper-gate actuators | Owned servo covers one food; three more of this class are required | on-hand | $0 |
| Paopaoyu P5 98Wh / 27000mAh power bank | Portable source for Pi, display, amp, and servo | On-hand bank. Listing: 100W AC outlet, 65W PD USB-C in/out, 12W USB, 18W USB | on-hand | $0 |
| M3 self-tapping screw set | Fastens printed parts | Enclosure assembly | on-hand | $0 |
| Dupont jumper wires | Connects Pi GPIO, breadboard, button, amp, and servo signal | Already on hand. Do not rebuy | on-hand | $0 |
| Keyboard | Developer input while building | Not on the finished machine | on-hand | $0 |
| Mouse | Developer input while building | Not on the finished machine | on-hand | $0 |

## Bought for CrowFeed

These were purchased for this project. Listing prices below sum to **$248.20** before tax. That matches the about **$250** paid.

| Item | What it does | Why needed | Status | Approx USD | Amazon |
| --- | --- | --- | --- | ---: | --- |
| 40-pin GPIO header, 2x20 breakaway, pack of 10 | Breaks out Pi Zero 2 W GPIO | Solder this to use button, servo signal, I2S audio, and breadboard wiring | bought | $6.49 | [2x20 GPIO header pack](https://www.amazon.com/Break-Away-2x20-pin-Strip-Header-Raspberry/dp/B0756KM7CY) |
| VCE mini-HDMI to HDMI adapter, 2-pack | Lets a full-size HDMI cable plug into the Pi Zero mini-HDMI port | Pi Zero 2 W uses mini-HDMI Type C | bought | $5.99 | [VCE mini-HDMI to HDMI adapter](https://www.amazon.com/VCE-Converter-Gold-Plated-Connectors-Projector/dp/B0FH2D6SDJ) |
| Hosyond 5-inch HDMI display, 1024x600 | Shows idle, spin, win, lose, and out-of-food screens | Listing reports 2.3W and includes HDMI cable, USB-C cable, HDMI adapter, stands, and screws. Nits are unpublished | bought | $42.99 | [Hosyond 5-inch 1024x600 HDMI](https://www.amazon.com/dp/B0FJY638N3) |
| MAX98357A I2S amplifier, 2-pack | Drives the speaker from Pi I2S | MVP audio cues. Uses GPIO 18, 19, and 21 | bought | $7.78 | [MAX98357A 2-pack](https://www.amazon.com/dp/B0DPJRLMDJ) |
| CQRobot 4 ohm 3W enclosed speakers, pair | Plays crow-facing sounds | MVP needs one speaker near the outer crow-facing edge | bought | $7.99 | [CQRobot 4 ohm 3W speakers](https://www.amazon.com/CQRobot-Enclosed-Speakers-Arduino-%C3%9731mm/dp/B0822Z4LPH) |
| MakerSpot 4-port micro-USB OTG hub | Extra USB ports for the USB mic, and for keyboard/mouse during bring-up | Pi Zero 2 W has one USB data port | bought | $7.59 | [MakerSpot 4-port OTG hub](https://www.amazon.com/dp/B01JL837X8) |
| Powlankou M3 hex nuts, 200-pack | Nuts for through-bolts and any machine-screw joints | Needed where a screw passes through a part | bought | $5.99 | [Powlankou M3 nuts, 200-pack](https://www.amazon.com/Powlankou-304-Stainless-Steel-Hex/dp/B082D6M295) |
| ELEGOO 4-piece solderless breadboard kit | Prototypes GPIO, button, audio, and power wiring | Two 830-point boards and two 400-point boards. This kit does not include jumper wires | bought | $9.59 | [ELEGOO 4-piece breadboard kit](https://www.amazon.com/dp/B0CXF1B6GB) |
| YIHUA 926 III soldering station | Solders the GPIO header, amp, and power wiring | Includes helping hands, solder, tips, tweezers, and a solder sucker | bought | $44.99 | [YIHUA 926 III soldering station](https://www.amazon.com/gp/product/B082F1RKTM) |
| ASHATA 60mm red LED arcade button | Crow-press input to start a round | Press switch can start a round. Listing says the LED working voltage is 12V, so the LED may not light from the 5V machine supply | bought | $8.24 | [ASHATA 60mm red LED button](https://www.amazon.com/753-Arcade-Buttons-Button-Switch/dp/B097DXZMFL) |
| minidodoca USB-A 2-pin pigtail, 6-pack | Feeds 5V from a bank USB-A port to the LFD-01M and button LED | USB Type-A male to red/black bare wire, 22AWG, rated 3A. Plug into the bank 18W USB-A port. Red to servo 5V and button LED+, black to common ground with Pi GND, servo GND, and LED- | bought | $9.99 | [minidodoca USB-A 2-pin pigtail 6-pack](https://www.amazon.com/minidodoca-Pigtail-Extension-Connector-Repair/dp/B0DKH99X1D) |
| Kadrick M3 heat-set inserts, 300-pack | Metal M3 threads pressed into printed plastic | Kit includes a heat-set insert tip for the soldering iron | bought | $9.99 | [Kadrick M3 heat-set inserts](https://www.amazon.com/dp/B0FD88XTV4) |
| CRAFTSMAN V20 drill/driver kit | Drills and assembles the printed enclosure | Includes drill, battery, charger, and one double-sided bit. Does not include drill bits | bought | $59.00 | [CRAFTSMAN V20 drill kit](https://www.amazon.com/dp/B07KKGXFF5) |
| NewTH USB mini microphone | Captures crow-side sound for synced live view | USB-A stick mic. Listing includes Raspberry Pi Zero 2 W. Plug into the OTG hub through the USB extension cable so the mic can sit at the crow-facing edge | bought | $8.99 | [NewTH USB mini microphone](https://www.amazon.com/NewTH-Microphone-Desktop-Omnidirectional-Raspberry/dp/B0HMCK7FTX) |
| USB-A male to female extension cable, 1.6 ft | Moves the USB mic from the hub to the crow-facing wall | USB 3.0 cable, backward compatible with USB 2.0. Male end plugs into the hub; female end takes the mic | bought | $12.59 | [USB-A male to female extension, 1.6 ft](https://www.amazon.com/Extension-High-Speed-Compatible-PlayStations-1-6ft/dp/B0DYH5V2F8) |

## Still to pay

| Item | What it does | Why needed | Status | Approx USD | Source |
| --- | --- | --- | --- | ---: | --- |
| Library 3D-print jobs | Prints the prototype enclosure, hoppers, metering pockets, and mechanism parts | Parts are designed here and paid at the library at print time. Do not buy a filament spool | buy | TBD at print time | Library 3D-printing service |
| Three extra LFD-01M-class servos | Hopper-gate actuators for the remaining three foods | Four foods need four servos. One LFD-01M is already owned. Do not invent an Amazon order; buy three of this class when ready | buy | ~$8–15 each | |

## Conditional

| Item | What it does | Why needed | Status | Approx USD |
| --- | --- | --- | --- | ---: |
| Extra LFD-01M-class servos, if a bought unit is not that class | Hopper-gate actuators | Required now: four servos, one per food. Price stays ~$8–15 each if a substitute class is chosen | buy/conditional | ~$8–15 each |
| 5V-capable button LED, or a 5V LED button | Lights the crow button from the machine supply | Buy only if the bought 12V-listed button LED does not light on 5V and the LED is still wanted | conditional | TBD |

## Dev-only — already on hand

Keyboard and mouse are developer tools, not crow-machine parts. Both are already on hand.

| Item | What it does | Why needed | Status | Approx USD |
| --- | --- | --- | --- | ---: |
| Keyboard | Developer input while building | Not on the finished machine | on-hand | $0 |
| Mouse | Developer input while building | Not on the finished machine | on-hand | $0 |

## Do not buy for MVP

| Item | What it does | Why not for MVP | Status | Approx USD |
| --- | --- | --- | --- | ---: |
| Separate servo UBEC / extra 5V supply | Extra regulator for the servo | On-hand bank 18W USB port is the servo rail | defer | $0 this MVP |
| USB-C PD charger, 30W | Charges the bank | Not needed; skip this buy | defer | $0 this MVP |
| Custom PCB | Replaces breadboard wiring | Out of MVP; prototype with modules first | defer | $0 this MVP |
| Extra USB cameras and later multi-cam hub | Additional views | MVP uses one CSI camera. Later multi-cam may need a hub and possibly a second Pi | defer | $0 this MVP |
| Mobile app store / phone-app services | Custom phone app | MVP live view is the phone browser | defer | $0 this MVP |
| Commercial weatherproof box / IP65 button | Outdoor enclosure / sealed button | User-built 3D-printed enclosure and arcade button are the MVP path | defer | $0 this MVP |
| Second Raspberry Pi | Extra compute for multi-cam | Buy later only if Zero 2 W cannot keep camera FPS | defer | $0 this MVP |
| Second 5-inch display | Spare panel | Hosyond 5-inch 1024x600 is already bought | defer | $0 this MVP |
| PLA filament spool | Prints enclosure parts at home | Library 3D-printing service covers printing. Pay per print job instead of buying filament | defer | $0 this MVP |

## Power architecture

On-hand bank: [Paopaoyu P5 98Wh / 27000mAh](https://www.amazon.com/Portable-27000mAh-Capacity-Business-Activities/dp/B0CLFY6TGQ). Listing outputs: 100W AC, 65W PD USB-C in/out, 12W USB, 18W USB.

- Pi Zero 2 W is powered through **micro-USB**, not USB-C. Use the **12W USB** port and the on-hand USB-to-micro cable.
- The four servos use a **separate 5V** rail with common ground. Do not power any LFD-01M from the Pi 5V pin. Use the **18W USB** port as that rail. 18W at 5V is 3.6A. One LFD-01M stall is up to 1.1A, so move only one servo at a time.
- Display uses the included USB-C cable. Confirm the bank USB-C port supplies 5V to the display.
- Amplifier can share the Pi 5V rail; allow extra current at loud playback.
- Do not use the AC outlet for MVP. USB ports are the 5V path.
- USB-C is both charge-in and PD-out on this bank, so charge-while-operating through that one USB-C port is not available. Charge-while-operating stays ideal, not mandatory.
- **Display is still a major load.** The bought Hosyond 5-inch 1024x600 listing reports 2.3W. Pi + camera + Wi-Fi + audio is roughly 4–7W. Keyboard/mouse are not part of the field load.
- The bought button LED is listed at 12V. Power the LED from the 18W USB 5V rail, not the Pi power pins. Tie LED ground to common ground. Test whether it lights on 5V. Do not feed it 12V from the AC outlet for MVP.

## Compatibility / missing parts

On-hand and bought parts do not complete the machine by themselves:

- Headerless Pi Zero 2 W needs the bought 40-pin GPIO header soldered on.
- Camera Module 3 Wide needs a Pi Zero 22-pin to 15-pin camera cable. That cable is already on hand.
- Pi Zero 2 W video is mini-HDMI. The bought VCE adapter converts that port to full-size HDMI. The bought display includes a full-size HDMI cable.
- Pi Zero 2 W has no onboard storage; the on-hand 32GB+ microSD card covers this.
- The on-hand USB-to-micro cable covers the 12W USB-to-Pi path.
- The bought minidodoca USB-A pigtail covers the 18W USB-to-servo 5V path and the button LED 5V tap. Each servo PWM still goes to its own GPIO pin. Button switch still goes to GPIO 17. Default servo pins: peanuts 12, blueberries 13, grapes 16, mealworms 20.
- The bought Craftsman drill kit does not include drill bits. Buy bits only if printed holes need drilling or enlarging.
- I2S amplifier uses GPIO 18, 19, and 21. The microphone must not reuse those pins.
- A USB microphone needs the Pi Zero USB data port, so the bought OTG hub is the MVP path.
- The bought USB extension cable lets the mic sit at the crow-facing edge while the hub stays with the Pi.
- Place microphone and speaker near the outer crow-facing edge.
- Jumper wires are already on hand.
- The bought button press switch can start a round. The listing says the LED is 12V, so LED-on-5V is unconfirmed.
- USB-C PD charger is not an MVP buy.
- Three extra LFD-01M-class servos are required, about $8–15 each. One servo is already owned. Do not invent Amazon orders for the extra three.

## Approximate totals

Already-on-hand hardware is listed separately from the CrowFeed purchase. Bought listing prices sum to $248.20 before tax, matching about $250 paid. Enclosure printing is paid at the library when parts are printed.

| Bucket | Approx USD |
| --- | ---: |
| **Bought for CrowFeed** | **$248.20** listing total, about **$250** paid |
| **Already on hand** (Pi, camera, bank, servo, jumper wires, and other pre-owned parts) | **$0 additional** |
| **Remaining Amazon MVP buy** | **Three extra LFD-01M-class servos, ~$8–15 each** |
| **Library 3D-print jobs** | **TBD at print time** |
| **Later / defer** (UBEC, charger, PCB, multi-cam, second Pi, app, weatherproof box, filament spool) | **$0 this MVP** |
| **Dev-only** (keyboard, mouse) | **$0; already on hand** |
| **Buy / conditional** extra servos | **~$8–15 each**, required; three more besides the owned LFD-01M |

Bought listing prices: GPIO $6.49, VCE mini-HDMI adapter $5.99, display $42.99, amp $7.78, speakers $7.99, OTG hub $7.59, M3 nuts $5.99, breadboard kit $9.59, YIHUA station $44.99, button $8.24, USB-A pigtail $9.99, heat-set inserts $9.99, drill kit $59.00, USB mic $8.99, USB extension $12.59.
