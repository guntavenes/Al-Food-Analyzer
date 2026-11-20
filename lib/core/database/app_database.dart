import 'dart:io';

import 'package:ai_food_analyzer/core/database/tables/food_analysis_records.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [FoodAnalysisRecords])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _openConnection());

  @override
  MigrationStrategy get migration {
    return MigrationStrategy(
      onCreate: (migrator) => migrator.createAll(),
      onUpgrade: (migrator, from, to) async {
        if (from < 1) {
          await migrator.createAll();
          return;
        }

        Future<bool> hasColumn(String name) async {
          final columns = await customSelect(
            'PRAGMA table_info(food_analysis_records)',
          ).get();
          return columns.any((column) => column.read<String>('name') == name);
        }

        Future<void> addIfMissing(
          String name,
          Future<void> Function() add,
        ) async {
          if (!await hasColumn(name)) {
            await add();
          }
        }

        if (from < 2) {
          await addIfMissing('sugar', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.sugar,
            );
          });
          await addIfMissing('sodium', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.sodium,
            );
          });
          await addIfMissing('serving_weight_grams', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.servingWeightGrams,
            );
          });
          await addIfMissing('health_score', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.healthScore,
            );
          });
          await addIfMissing('warnings_json', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.warningsJson,
            );
          });
          await addIfMissing('detected_foods_json', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.detectedFoodsJson,
            );
          });
        }
        if (from < 3) {
          await addIfMissing('is_favorite', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.isFavorite,
            );
          });
        }
        if (from < 4) {
          // SQLite doesn't allow adding a UNIQUE column with ALTER TABLE.
          // Add the nullable column first, then enforce uniqueness with an
          // index. The column checks also repair databases left half-migrated
          // by older app builds without deleting the user's history.
          await addIfMissing('remote_id', () async {
            await customStatement(
              'ALTER TABLE food_analysis_records '
              'ADD COLUMN remote_id TEXT NULL',
            );
          });
          await customStatement(
            'CREATE UNIQUE INDEX IF NOT EXISTS '
            'food_analysis_records_remote_id_unique '
            'ON food_analysis_records(remote_id)',
          );
        }
        if (from < 5) {
          await addIfMissing('is_consumed', () async {
            await migrator.addColumn(
              foodAnalysisRecords,
              foodAnalysisRecords.isConsumed,
            );
          });
        }
      },
      beforeOpen: (details) async {
        await customStatement('PRAGMA foreign_keys = ON');
      },
    );
  }

  @override
  int get schemaVersion => 5;
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final documentsDirectory = await getApplicationDocumentsDirectory();
    final databaseFile = File(
      p.join(documentsDirectory.path, 'ai_food_analyzer.sqlite'),
    );

    return NativeDatabase.createInBackground(databaseFile);
  });
}
