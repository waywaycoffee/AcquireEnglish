package com.acquire.english

import android.app.Application
import android.util.Log
import androidx.work.WorkManager
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor

/**
 * Keep one Flutter engine for the process lifetime.
 *
 * Xiaomi/HyperOS often keeps the process after MainActivity is destroyed
 * (WorkManager, FGS, overlay). Recreating a FlutterEngine then hits
 * FlutterJNI.performNativeAttach SIGSEGV (null Dart VM).
 */
class AcquireEnglishApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        migrateLegacyBackgroundWork()
        warmMainFlutterEngine()
    }

    private fun migrateLegacyBackgroundWork() {
        val preferences = getSharedPreferences("background_work_migrations", MODE_PRIVATE)
        val migration = "coalesce_subtitle_nudges_v1"
        if (preferences.getBoolean(migration, false)) {
            return
        }
        try {
            WorkManager.getInstance(this)
                .cancelAllWorkByTag("dev.fluttercommunity.workmanager.BackgroundWorker")
            preferences.edit().putBoolean(migration, true).apply()
        } catch (error: Exception) {
            Log.w(TAG, "Could not migrate background reminders", error)
        }
    }

    private fun warmMainFlutterEngine() {
        if (FlutterEngineCache.getInstance().get(ENGINE_ID) != null) {
            return
        }
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(this)
            loader.ensureInitializationComplete(this, null)
            val engine = FlutterEngine(this)
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint.createDefault(),
            )
            FlutterEngineCache.getInstance().put(ENGINE_ID, engine)
        } catch (error: Exception) {
            Log.e(TAG, "Failed to cache Flutter engine", error)
        }
    }

    companion object {
        const val ENGINE_ID = "ae_main"
        private const val TAG = "AcquireEnglish"
    }
}
