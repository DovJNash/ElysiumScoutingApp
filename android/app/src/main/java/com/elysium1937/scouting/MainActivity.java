package com.elysium1937.scouting;

import android.view.WindowManager;

import androidx.annotation.NonNull;

import io.flutter.embedding.android.FlutterFragmentActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;

// FlutterFragmentActivity: needed for the fingerprint / face prompt.
public class MainActivity extends FlutterFragmentActivity {
    // V2.3: the screen stays on while a match is scouted (keep_awake_io.dart).
    @Override
    public void configureFlutterEngine(@NonNull FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);
        new AppUpdates(this, flutterEngine.getDartExecutor().getBinaryMessenger());
        new MethodChannel(flutterEngine.getDartExecutor().getBinaryMessenger(), "elysium/screen")
            .setMethodCallHandler((call, result) -> {
                if (!call.method.equals("keepOn")) {
                    result.notImplemented();
                    return;
                }
                if (Boolean.TRUE.equals(call.arguments)) {
                    getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                } else {
                    getWindow().clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON);
                }
                result.success(null);
            });
    }
}
