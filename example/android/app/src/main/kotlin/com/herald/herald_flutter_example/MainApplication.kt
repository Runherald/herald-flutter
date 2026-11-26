package com.herald.herald_flutter_example

import android.app.Application
import com.herald.sdk.Herald
import com.herald.sdk.HeraldOptions
import com.herald.sdk.LogLevel

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Starts the SDK before the first activity, so it sees the app open and a launching push tap. On Android these
        // options win: Herald.configure in Dart (main.dart) is then ignored, options included. Keep the two in step.
        Herald.configure(this, "YOUR_APP_KEY", "https://YOUR_HERALD_HOST", HeraldOptions(logLevel = LogLevel.DEBUG))
    }
}
