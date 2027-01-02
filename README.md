# RE Tripper for iPhone

An unofficial iPhone app for the Royal Enfield **Tripper Pod**: a full map on the phone and turn arrows on the Pod.
It is an iOS version of [RE_tripper](https://github.com/gabrieland2-ops/RE_tripper), based on Cruizer by neo.

**Status:** 1.0 and 1.3 were confirmed on a Hunter 350 Pod. What's new in 1.4 passes its automated tests, but the
compass and roundabout numbers have not been checked on a Pod with this app yet.

## Features

- Full-screen map with large turn directions, speed and arrival time, upright or sideways.
- Wrong-turn and wrong-way warnings on the phone, by voice and as Pod icons.
- Bends in the road on the Pod, as well as junctions.
- Trips: every ride with a route is saved on the iPhone, with a map, stats, replay and GPX export. Exports hide the first
  and last 200 m unless you turn that off.
- Compass on the Pod when there's no route, and exit numbers at roundabouts.
- Add, rename and delete bikes, each with its own Pod. Recent destinations, kept on the phone.
- Layouts for every iPhone that runs iOS 17, upright and sideways. CI checks four sizes, from iPhone SE to Pro Max.
- Pod bottom line: arrival time, distance left, or alternating. Day or night screen, automatic or fixed.
- Incoming calls on the Pod. Once you answer, directions come back.
- Road or satellite map, with day and night colours.
- Settings > Advanced: simulated ride, wrong-turn test, icon tester and experimental options.

The Pod draws its own icons and cannot show a map or text.

## What differs from the Android app

- iOS doesn't let apps read Google Maps notifications, so this app plans its own routes with Apple Maps.
- Paste a Google Maps link to use it as the destination. The route is still Apple's.
- Speed cameras and the fuel log are not included.

## Install with a Mac

1. Install Xcode 16 or later and open `RETripper.xcodeproj`.
2. Select the RETripper target > Signing & Capabilities. Pick your Apple ID team and change
   `com.example.retripper` to something unique.
3. Connect the iPhone (iOS 17+), turn on Developer Mode when asked, and press Run.
4. On the iPhone, trust yourself under Settings > General > VPN & Device Management.

## Install without a Mac

1. Push this folder to a GitHub repository. Keep the `.github` folder, which is hidden on some computers.
2. Open Actions > iOS build. Download `RETripper-unsigned` when it finishes and unzip it.
3. Sign and install the IPA with a sideloading tool such as Sideloadly or AltStore.

With a free Apple ID the app stops opening after 7 days until you install it again.

## First test, parked

1. Force-quit the Royal Enfield app. The Pod accepts one phone at a time.
2. Open this app, allow Bluetooth and Location, then turn the ignition on. The Pod is only findable for about 30 seconds.
3. Type the 6-digit PIN from the Pod.
4. Search for a place, start the route, then tap Settings > Advanced > Simulate this ride. Compare the Pod with the phone.
5. If a turn icon looks wrong, try codes in Settings > Advanced > Send a test icon.

If it connects but shows nothing, use Settings > Advanced > Forget this Pod, then Connect to pair again.
Settings > Advanced > Pod messages shows what the Pod sends back.

## Riding

- Routes are for cars. Some expressways ban two-wheelers, so follow the signs. "Avoid highways" is on by default.
- Set the route before moving, and don't rely on this app until it has worked on short, familiar rides.

## Tests

`swift test`

## Licence

GPL-3.0-or-later, like the original. If you share the app, share its source too. See `LICENSE` and `NOTICE.md`.
Not affiliated with or supported by Royal Enfield, Apple or Google.
