# Exercise figures

Cropped from [Open Exercise Illustrations](https://github.com/hitmanrepo/open-exercise-illustrations), which is in the public domain (CC0). They were made with AI and not reviewed by a coach.

- `large/` is only in the iPhone app; `small/` is in both.
- `figures.json` links exercise names to pictures. A name is its lowercase words without accents, symbols or a plural `s`, in alphabetical order; `ExerciseFigures.key` makes it. Add a name only when the picture shows that very exercise: without one, the app shows none.
- `models`, in the same file, links names to the 3D exercises of [talktofit-3d-exercises](https://github.com/cihataykas/talktofit-3d-exercises) (MIT; its gym machines come from [gym3d](https://github.com/devteamdrew/gym3d), also MIT). The build copies them into the iPhone app, with both licenses.
- `light/` has the start and the end of each of those models as transparent pictures, for the paper ground. To make them again: serve `web/` of the 3D repository with Vite, take a screenshot of `sheet.html?label=0&views=home&n=2&zoom=1.05&size=480x360&ids=ID` for each id into a folder, as `ID.png`, and run `python3 scripts/light_figures.py FOLDER`.
