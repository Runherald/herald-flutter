package com.herald.herald_flutter_example

import android.app.Application
import com.herald.sdk.Herald

class MainApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        // Starts the SDK before the first activity, so it sees the app open. Herald.configure in Dart is then ignored.
        Herald.configure(this, "YOUR_APP_KEY", "https://YOUR_HERALD_HOST")
    }
}
