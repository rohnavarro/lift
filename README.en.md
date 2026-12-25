# Kilo

[Português](README.md)

A free, open source Apple Watch and iPhone app that will detect your sets and count your gym reps using the watch sensors.

Most apps try to guess which exercise you are doing. Kilo doesn't have to: **it follows your workout plan**, so it only needs to find out when the set starts, when it ends and how many reps you did.

- No account, no tracking: [your data stays on your devices](PRIVACY.md). If you want, send a copy to [a server of your own](server/README.md).
- For leg exercises, where the wrist barely moves, the iPhone becomes the sensor: secured to the machine or in your pocket.

## Current status

The app already logs a whole workout, but counting was tuned on a few real recordings and a public dataset, so **there is no real accuracy to report yet**. That is why it also records labeled sets: they will make it possible to tune the counting.

| Phase | What | Status |
|---|---|---|
| 1 | Record sets on the watch and iPhone; Python analysis | Ready to try on devices |
| 2 | Count reps live on the watch | Ready to try on devices |
| 3 | Workout plan, Hevy and Apple Health | Ready to try on devices |
| 4 | Public TestFlight and App Store | Planned |

## Workouts

Start an empty workout or one from a routine. The iPhone shows each set with the load of the last time, and the watch counts the reps and checks the set in the table. Both let you correct it. You can finish the workout on either one. Warm-up sets have their own rest.

Create routines in the app, import yours from Hevy (requires Hevy Pro) or use a JSON file like [this example](Packages/Core/Tests/CoreTests/plan-example.json). They also show up on the watch, to train without the iPhone.

## Sleep

The Sleep tab reads your nights from Apple Health: the stages (from the Apple Watch itself), a sleep score, heart rate, heart rate variability, breathing, wrist temperature and blood oxygen, each compared with your own last two weeks. It also compares how much you lift after a full night and after a short one.

On the watch, the smart alarm vibrates in the 30 minutes before the alarm, when it feels light sleep. Then the watch checks that you got up (steps, an awake heart and the watch on your wrist) before calling off the iPhone's alarm, and vibrates again if you go back to bed. How it works and what still needs calibrating: [docs/sono.md](docs/sono.md) (Portuguese).

## Recording a good set

1. On the watch, open **Record a set**, choose the exercise and tap **Start**.
2. Stay still for 3 seconds, do the set, then stay still for another 3 seconds.
3. Tap **Stop** and enter the reps you actually did.
4. The recording goes to your iPhone, where you can export the CSV.

For leg machines, use **Use iPhone as sensor**. Secure the iPhone firmly, away from moving parts.

## Building

iOS 26 and watchOS 26 are required. [XcodeGen](https://github.com/yonaskolb/XcodeGen) generates the Xcode project from `project.yml`:

```sh
brew install xcodegen
xcodegen generate
open Kilo.xcodeproj
```

No Mac? GitHub Actions builds both apps on every push, including on your fork. On Linux you can test the logic and the analysis:

```sh
# Swift logic
docker run --rm -v "$PWD:/w" -w /w swift:6.2 swift test --package-path Packages/Core

# Python analysis
cd analysis
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
.venv/bin/python -m unittest
.venv/bin/python report.py FOLDER_WITH_CSVS --plot out
```

| Folder | Contents |
|---|---|
| `Packages/Core` | Recording format and logic, without Apple frameworks |
| `Shared`, `iOS`, `Watch` | SwiftUI apps |
| `analysis` | Set detection, counting, charts and accuracy report |

## Contributing

Code, translations and recordings are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

## Support the project

Kilo is and will remain free. There are no donation links inside the app.

<!-- TODO: replace the placeholders below before announcing the project. -->
- GitHub Sponsors: `COMING SOON`
- Ko-fi: `COMING SOON`
- Pix (Brazil): `RANDOM KEY COMING SOON` (with QR code)

## License

[GPL-3.0](LICENSE). Reading the scale comes from [openScale](https://github.com/oliexdev/openScale), also GPL. The 3D exercises come from [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) and their machines from [gym3d](https://github.com/devteamdrew/gym3d), both MIT.
