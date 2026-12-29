package com.elysium1937.scouting;

import android.app.Activity;
import android.app.DownloadManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.Settings;

import androidx.core.content.FileProvider;

import java.io.File;
import java.util.HashMap;
import java.util.Map;

import io.flutter.plugin.common.BinaryMessenger;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * New versions of the app (V3.1.2). Android's own DownloadManager downloads
 * them, so a download goes on in another app and also when this one is closed,
 * and a finished file is kept and used again.
 */
class AppUpdates {
    private static final String APK = "application/vnd.android.package-archive";

    /** The app before V3.1.0. Android sees it as another app. */
    private static final String OLD_APP = "com.example.elysium_scouting_app";

    private final Activity activity;

    AppUpdates(Activity activity, BinaryMessenger messenger) {
        this.activity = activity;
        new MethodChannel(messenger, "elysium/updates").setMethodCallHandler(this::onCall);
    }

    private void onCall(MethodCall call, MethodChannel.Result result) {
        try {
            String version = call.argument("version");
            Number size = call.argument("size");
            long bytes = size == null ? 0 : size.longValue();
            switch (call.method) {
                case "start":
                    start(call.argument("url"), version, bytes, call.argument("title"));
                    result.success(null);
                    break;
                case "status":
                    result.success(status(version, bytes));
                    break;
                case "install":
                    result.success(install(version));
                    break;
                case "clean":
                    clean(version);
                    result.success(null);
                    break;
                case "oldApp":
                    result.success(isInstalled(OLD_APP));
                    break;
                default:
                    result.notImplemented();
            }
        } catch (Exception e) {
            result.error("update", String.valueOf(e.getMessage()), null);
        }
    }

    private SharedPreferences saved() {
        return activity.getSharedPreferences("elysium_updates", Context.MODE_PRIVATE);
    }

    private DownloadManager downloads() {
        return (DownloadManager) activity.getSystemService(Context.DOWNLOAD_SERVICE);
    }

    private File file(String version) {
        return new File(
            activity.getExternalFilesDir(Environment.DIRECTORY_DOWNLOADS),
            "elysium-" + version + ".apk");
    }

    private void start(String url, String version, long size, String title) {
        Object state = status(version, size).get("state");
        if ("ready".equals(state) || "running".equals(state)) return;
        long before = saved().getLong(version, -1);
        if (before >= 0) downloads().remove(before);
        // Half a file, or one that is not this version.
        file(version).delete();
        long id = downloads().enqueue(
            new DownloadManager.Request(Uri.parse(url))
                .setTitle(title)
                .setMimeType(APK)
                .setNotificationVisibility(
                    DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setDestinationInExternalFilesDir(
                    activity, Environment.DIRECTORY_DOWNLOADS, file(version).getName()));
        saved().edit().putLong(version, id).apply();
    }

    /** none, running (with progress 0 to 1, or -1), ready or failed. */
    private Map<String, Object> status(String version, long size) {
        Map<String, Object> answer = new HashMap<>();
        answer.put("state", "none");
        long id = saved().getLong(version, -1);
        if (id < 0) return answer;
        try (Cursor row = downloads().query(new DownloadManager.Query().setFilterById(id))) {
            if (row == null || !row.moveToFirst()) {
                // Removed from Android's list; the file may still be whole.
                if (isWhole(version, size)) answer.put("state", "ready");
                return answer;
            }
            int state = row.getInt(row.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS));
            if (state == DownloadManager.STATUS_SUCCESSFUL) {
                answer.put("state", isWhole(version, size) ? "ready" : "none");
            } else if (state == DownloadManager.STATUS_FAILED) {
                answer.put("state", "failed");
            } else {
                long done = row.getLong(row.getColumnIndexOrThrow(
                    DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR));
                long all = row.getLong(row.getColumnIndexOrThrow(
                    DownloadManager.COLUMN_TOTAL_SIZE_BYTES));
                answer.put("state", "running");
                answer.put("progress", all > 0 ? (double) done / all : -1.0);
            }
        }
        return answer;
    }

    /** The whole file, and really this app in this version. */
    private boolean isWhole(String version, long size) {
        File file = file(version);
        if (!file.exists() || (size > 0 && file.length() != size)) return false;
        PackageInfo info =
            activity.getPackageManager().getPackageArchiveInfo(file.getPath(), 0);
        return info != null
            && activity.getPackageName().equals(info.packageName)
            && version.equals(info.versionName);
    }

    /** Opens Android's installer. "permission": the user has to allow it first. */
    private String install(String version) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O
            && !activity.getPackageManager().canRequestPackageInstalls()) {
            activity.startActivity(new Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + activity.getPackageName())));
            return "permission";
        }
        Uri uri = FileProvider.getUriForFile(
            activity, activity.getPackageName() + ".updates", file(version));
        activity.startActivity(new Intent(Intent.ACTION_VIEW)
            .setDataAndType(uri, APK)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION | Intent.FLAG_ACTIVITY_NEW_TASK));
        return "opened";
    }

    /** Removes the downloads of other versions than [keep] (null: all). */
    private void clean(String keep) {
        SharedPreferences.Editor edit = saved().edit();
        for (Map.Entry<String, ?> entry : saved().getAll().entrySet()) {
            if (entry.getKey().equals(keep) || !(entry.getValue() instanceof Long)) continue;
            downloads().remove((Long) entry.getValue());
            file(entry.getKey()).delete();
            edit.remove(entry.getKey());
        }
        edit.apply();
    }

    private boolean isInstalled(String id) {
        try {
            activity.getPackageManager().getPackageInfo(id, 0);
            return true;
        } catch (PackageManager.NameNotFoundException e) {
            return false;
        }
    }
}
