import 'package:drift/drift.dart';
import 'database.dart';

const _seed = <String, List<String>>{
  'Chest': ['Bench Press', 'Incline Bench Press', 'Dumbbell Press', 'Incline Dumbbell Press',
            'Chest Press Machine', 'Incline Press Machine', 'Smith Machine Bench Press',
            'Low to High Cable Fly', 'High to Low Cable Fly', 'Cable Crossover', 'Pec Fly Machine',
            'Push-Up', 'Dip'],
  'Back': ['Barbell Row', 'Dumbbell Row', 'Seated Cable Row', 'T-Bar Row', 'Humble Row', 'Row Machine', 'Low Row Machine',
           'Pull-Up', 'Chin up', 'Pulldown', 'Single Arm Pulldown',
           'Face Pull', 'Lat Pull Over', 'Shrug', 'Hyperextension', 'Y Raise'],
  'Shoulders': ['Military Press', 'Dumbbell Shoulder Press', 'Landmine Press', 'Machine Shoulder Press',
                'Cable Lateral Raise', 'Dumbbell Lateral Raise', 'Front Raise',
                'Face Pull', 'Rear Delt Fly', 'Upright Row', 'Rotator Cuff Cable'],
  'Legs': ['Squat', 'Front Squat', 'Hack Squat', 'Leg Press',  
           'Barbell Hip Thrust', 'Deadlift', 'Hex Bar Deadlift', 'Romanian Deadlift',
           'Lunge', 'Barbell Split Squat', 'Bulgarian Split Squat', 'Single Leg RDL',
           'Leg Extension', 'Leg Curl', 'Seated Calf Raise', 'Standing Calf Raise',
           'Abductor Machine', 'Adductor Machine', 'Swiss Ball Hamstring Curl', 'Glute Kickback'],
  'Biceps': ['Barbell Bicep Curl', 'Dumbbell Curl', 'Hammer Curl',
             'Concentration Curl', 'Preacher Curl', 'Bayesian Curl', 'Cable Curl'],
  'Triceps': ['Triceps Pushdown', 'Skull Crusher', 'Overhead Triceps Extension',
              'Katana Extension', 'Triceps Kickback'],
  'Core': ['McGill Big 3', 'Hanging Leg Raise', 'Cable Crunch', 'Ab Wheel',
           'Pallof Press', 'Farmers Carry', 'Oblique Cable Crunch'],
};

Future<void> seedExercises(AppDatabase db) async {
  await db.batch((batch) {
    batch.insertAll(
      db.exercises,
      [
        for (final entry in _seed.entries)
          for (final name in entry.value)
            ExercisesCompanion.insert(name: name, muscleGroup: entry.key),
      ],
      mode: InsertMode.insertOrIgnore,
    );
  });
}