import 'package:drift/drift.dart';
import 'database.dart';
import 'exercise_types.dart';

class _Seed {
  const _Seed(
    this.name,
    this.group, {
      this.type = TrackingType.weightReps,
      this.sided = false,
    }
  );
    final String name;
    final String group;
    final TrackingType type;
    final bool sided;
}

const _seed = <_Seed>[
  // Chest
  _Seed('Bench Press', 'Chest'),
  _Seed('Incline Bench Press', 'Chest'),
  _Seed('Dumbbell Press', 'Chest'),
  _Seed('Incline Dumbbell Press', 'Chest'),
  _Seed('Chest Press Machine', 'Chest'),
  _Seed('Incline Press Machine', 'Chest'),
  _Seed('Smith Machine Bench Press', 'Chest'),
  _Seed('Low to High Cable Fly', 'Chest', sided: true),
  _Seed('High to Low Cable Fly', 'Chest', sided: true),
  _Seed('Cable Crossover', 'Chest'),
  _Seed('Pec Fly Machine', 'Chest'),
  _Seed('Push-Up', 'Chest', type: TrackingType.bodyweightReps),
  _Seed('Dip', 'Chest', type: TrackingType.bodyweightReps),
  // Back
  _Seed('Barbell Row', 'Back'),
  _Seed('Dumbbell Row', 'Back', sided: true),
  _Seed('Seated Cable Row', 'Back'),
  _Seed('T-Bar Row', 'Back'),
  _Seed('Humble Row', 'Back'),
  _Seed('Row Machine', 'Back'),
  _Seed('Low Row Machine', 'Back'),
  _Seed('Pull-Up', 'Back', type: TrackingType.bodyweightReps),
  _Seed('Chin up', 'Back', type: TrackingType.bodyweightReps),
  _Seed('Pulldown', 'Back'),
  _Seed('Single Arm Pulldown', 'Back', sided: true),
  _Seed('Face Pull', 'Back'),
  _Seed('Lat Pull Over', 'Back'),
  _Seed('Shrug', 'Back'),
  _Seed('Hyperextension', 'Back', type: TrackingType.bodyweightReps),
  _Seed('Y Raise', 'Back'),
  // Shoulders
  _Seed('Military Press', 'Shoulders'),
  _Seed('Dumbbell Shoulder Press', 'Shoulders'),
  _Seed('Landmine Press', 'Shoulders', sided: true),
  _Seed('Machine Shoulder Press', 'Shoulders'),
  _Seed('Cable Lateral Raise', 'Shoulders'),
  _Seed('Dumbbell Lateral Raise', 'Shoulders', sided: true),
  _Seed('Front Raise', 'Shoulders', sided: true),
  _Seed('Face Pull', 'Shoulders'),
  _Seed('Rear Delt Fly', 'Shoulders', sided: true),
  _Seed('Upright Row', 'Shoulders'),
  _Seed('Rotator Cuff Cable', 'Shoulders', sided: true),
  // Legs
  _Seed('Squat', 'Legs'),
  _Seed('Front Squat', 'Legs'),
  _Seed('Hack Squat', 'Legs'),
  _Seed('Leg Press', 'Legs'),
  _Seed('Barbell Hip Thrust', 'Legs'),
  _Seed('Deadlift', 'Legs'),
  _Seed('Hex Bar Deadlift', 'Legs'),
  _Seed('Romanian Deadlift', 'Legs'),
  _Seed('Lunge', 'Legs', sided: true),
  _Seed('Barbell Split Squat', 'Legs', sided: true),
  _Seed('Bulgarian Split Squat', 'Legs', sided: true),
  _Seed('Single Leg RDL', 'Legs', sided: true),
  _Seed('Leg Extension', 'Legs', sided: true),
  _Seed('Leg Curl', 'Legs', sided: true),
  _Seed('Seated Calf Raise', 'Legs'),
  _Seed('Standing Calf Raise', 'Legs'),
  _Seed('Abductor Machine', 'Legs'),
  _Seed('Adductor Machine', 'Legs'),
  _Seed('Swiss Ball Hamstring Curl', 'Legs', type: TrackingType.bodyweightReps),
  _Seed('Glute Kickback', 'Legs', sided: true),
  // Biceps
  _Seed('Barbell Bicep Curl', 'Biceps'),
  _Seed('Dumbbell Curl', 'Biceps', sided: true),
  _Seed('Hammer Curl', 'Biceps', sided: true),
  _Seed('Concentration Curl', 'Biceps', sided: true),
  _Seed('Preacher Curl', 'Biceps'),
  _Seed('Bayesian Curl', 'Biceps', sided: true),
  _Seed('Cable Curl', 'Biceps', sided: true),
  // Triceps
  _Seed('Triceps Pushdown', 'Triceps'),
  _Seed('Skull Crusher', 'Triceps'),
  _Seed('Overhead Triceps Extension', 'Triceps'),
  _Seed('Katana Extension', 'Triceps', sided: true),
  _Seed('Triceps Kickback', 'Triceps', sided: true),
  // Core
  _Seed('McGill Big 3', 'Core'),
  _Seed('Hanging Leg Raise', 'Core'),
  _Seed('Cable Crunch', 'Core'),
  _Seed('Ab Wheel', 'Core', type: TrackingType.bodyweightReps),
  _Seed('Pallof Press', 'Core'),
  _Seed('Farmers Carry', 'Core', type: TrackingType.weightDistance),
  _Seed('Oblique Cable Crunch', 'Core'),
  // Cardio
  _Seed('Treadmill', 'Cardio', type: TrackingType.cardio),
  _Seed('Spin bike', 'Cardio', type: TrackingType.cardio),
  _Seed('Rowing Machine', 'Cardio', type: TrackingType.cardio),
  _Seed('Stair Climber', 'Cardio', type: TrackingType.cardio),
  _Seed('Ski Ergometer', 'Cardio', type: TrackingType.cardio),
  _Seed('Sled Push', 'Cardio', type: TrackingType.cardio),
  _Seed('Sled Pull', 'Cardio', type: TrackingType.cardio),
];

Future<void> seedExercises(AppDatabase db) async {
  await db.batch((batch) {
    batch.insertAll(
      db.exercises,
      [
        for (final s in _seed)
          ExercisesCompanion.insert(
            name: s.name,
            muscleGroup: s.group,
            trackingType: Value(s.type.name),
            isUnilateral: Value(s.sided),
          ),
      ],
      mode: InsertMode.insertOrIgnore,
    );
  });
}