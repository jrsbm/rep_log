
# RepLog

A simple, private workout log for Android. Track your exercises, sets, weights and reps, see your progress, and export everything to Excel. All your data stays on your phone. There is no account, no cloud and no internet connection needed.

## Features

### Logging workouts

- Start a workout for today, or add one for any past date.
- Add exercises and log sets with **weight, reps and RPE**. The +/− buttons make quick changes easy, and a new set is prefilled from your last set or from your last session.
- A **"Last time"** line on each exercise shows what you did in your previous workout.
- **Warm-up, drop and normal sets.** Sets are normal by default. Warm-up sets are kept out of your volume, set and rep totals and your personal records, so they never distort your statistics.
- **Supersets.** Tap *Add superset exercise* at the bottom of an exercise to link another exercise to it. The cards are connected on screen, but each exercise keeps its own history and statistics.
- **Notes.** Keep a note on an exercise (for example "seat height 4") and a note on an exercise in a particular workout.

### Exercises

- A ready-made list of common exercises, plus your own custom ones.
- Exercise types: **weight × reps**, **bodyweight × reps**, **assisted × reps**, **weight × time**, **weight × distance**, **cardio** (time and/or distance), and **note only** (for things like a warm-up or stretching).
- **Single-sided exercises** (one arm or leg at a time) have *Add left* and *Add right* buttons. The left and right results are shown side by side.
- Search that forgives spelling: "push up", "pushup" and "push-up" all find the same exercise.

### Log

- Your workouts, newest first, grouped by month, with the exercises, number of sets and total volume.
- Tap a workout to edit it, change its date, or delete it.

### Progress and statistics

- **Per exercise:** a chart of your progress, your personal bests with the date you first reached them, and a list of every session. What counts as "best" depends on the exercise type, for example estimated 1RM, most reps, least assistance, longest time or farthest distance. Left and right are tracked separately.
- **Statistics tab:** one chart for **workouts, volume, total sets or total reps** per week or per month. It also shows your **most recent PR** and your best **squat, bench press and deadlift**.

### Excel export and import

- **Export** your whole log to an `.xlsx` file with a *Log* sheet (one row per set), a *Summary* sheet (best result per exercise) and an *Exercises* sheet. Open it in Excel or Google Sheets and filter, chart or pivot as you like.
- **Import** the same file to restore a backup or move to a new phone. You always see a preview before anything changes. Import only adds data, never deletes, and skips workouts you already have.

## Installing the app (APK)

RepLog is installed directly from an APK file, not from the Play Store. This takes about two minutes.

### 1. Get the APK file

Download `app-release.apk` from the **latest release** on this repository's *Releases* page. If someone sent you the file instead, save it on your phone, for example in *Downloads*.

### 2. Allow installing from your browser or file manager

Android blocks installs from outside the Play Store until you allow it for the app you open the file with. The exact menu names differ a little between phone brands.

1. Open the APK file from your **Downloads** folder (or tap the download notification).
2. If Android says *"For your security, your phone isn't allowed to install unknown apps from this source"*, tap **Settings**.
3. Turn on **Allow from this source**, then press the back button.

You can switch this off again after installing.

### 3. Install

1. Tap **Install**.
2. If Google Play Protect says the app is from an unknown developer or hasn't been scanned, tap **More details → Install anyway**. This message appears for every app that is not published on the Play Store.
3. Tap **Open**. RepLog is also now in your app list.

### Updating to a newer version

Install the new APK the same way, over the old one. Your data is kept.

### Uninstalling

Uninstalling the app **deletes all your workout data**. Export to Excel first (see below) if you want to keep it.

### Troubleshooting

- **"App not installed"**: you may already have a version signed with a different key, for example a test version. Export your data if you have any, uninstall the old app, and install again.
- **"Can't open file" or "parse error"**: the download is probably incomplete or damaged. Download it again.
- **Nothing happens when you tap the file**: open it from a file manager app instead, such as *Files by Google*.

## Using the app

1. Open the **Log** tab and tap **Add new workout**. Today is already selected, so tap **OK** (or pick another date).
2. Tap **Add exercise**, search for an exercise, and select it.
3. Tap **Add set**, enter the weight and reps, and tap **Save**. Tap a set to change or delete it.
4. Tap **Add superset exercise** to link a second exercise to the first.
5. Look at your numbers in the **Statistics** tab, or tap the chart icon next to an exercise in the **Exercises** tab.

### Back up and restore your data

- **Back up:** in the **Log** tab, tap the ⋮ menu → **Export to Excel**, then save the file to Drive, email it to yourself, or copy it to your computer.
- **Restore:** tap ⋮ → **Import from Excel** and choose the file. Check the preview and tap **Import**.

Do this regularly. It is the only copy of your data besides the phone itself.

## Privacy

RepLog works completely offline. It has no account and sends nothing anywhere. Your data is stored in a local database on your phone. Files leave the phone only when you choose to export or share them.

## For developers

Built with Flutter. Data is stored with [Drift](https://drift.simonbinder.eu/) (SQLite), state is managed with Riverpod, charts use `fl_chart`, and Excel files use the `excel` package.

### Run it

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run
```

### Test it

```bash
flutter analyze
flutter test
```

### Project layout

```
lib/
  data/          database tables, repositories, exercise types, import models
  features/
    log/         the Log tab
    workout/     logging exercises and sets
    exercises/   exercise library
    progress/    per-exercise progress and personal bests
    statistics/  statistics tab, PR detection
    export/      Excel export
    import/      Excel import with preview
    common/      shared formatting and dialogs
test/            unit tests for the data and logic layers
```

### Database changes

The database is created fresh on first launch. Once real data is stored on devices, any change to the tables needs a version bump and a migration. A migration test builds a database in the old format and checks that the data survives the upgrade.

### Release build

The release APK is signed with a private key that is **not** in this repository. See `android/key.properties` (ignored by Git) and keep a backup of your keystore file. Without the same key you cannot install updates over an existing install.

```bash
flutter build apk --release
```

The APK is created in `build/app/outputs/flutter-apk/app-release.apk`.

## License

Add your license here (for example MIT), or leave all rights reserved.
