import os, re, shutil

APP = 'yoga_app'
PKG = 'com/yogastreak/yoga_streak'
MAIN = f'{APP}/android/app/src/main'

shutil.copy('pubspec.yaml', f'{APP}/pubspec.yaml')
shutil.copy('main.dart', f'{APP}/lib/main.dart')
shutil.rmtree(f'{APP}/test', ignore_errors=True)


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, 'w', encoding='utf-8') as f:
        f.write(text)


# ── Виджет ──
write(f'{MAIN}/kotlin/{PKG}/YogaWidget.kt', '''package com.yogastreak.yoga_streak

import android.appwidget.AppWidgetManager
import android.content.Context
import android.content.SharedPreferences
import android.widget.RemoteViews
import es.antonborri.home_widget.HomeWidgetLaunchIntent
import es.antonborri.home_widget.HomeWidgetProvider

class YogaWidget : HomeWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
        widgetData: SharedPreferences
    ) {
        appWidgetIds.forEach { id ->
            val views = RemoteViews(context.packageName, R.layout.yoga_widget).apply {
                setTextViewText(R.id.w_streak, widgetData.getString("streak", "🔥 0"))
                setTextViewText(R.id.w_label, widgetData.getString("label", "дней подряд"))
                setTextViewText(R.id.w_poses, widgetData.getString("poses", "Открой приложение"))
                setTextViewText(R.id.w_status, widgetData.getString("status", ""))
                val pi = HomeWidgetLaunchIntent.getActivity(context, MainActivity::class.java)
                setOnClickPendingIntent(R.id.w_root, pi)
            }
            appWidgetManager.updateAppWidget(id, views)
        }
    }
}
''')

write(f'{MAIN}/res/layout/yoga_widget.xml', '''<?xml version="1.0" encoding="utf-8"?>
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    android:id="@+id/w_root"
    android:layout_width="match_parent"
    android:layout_height="match_parent"
    android:orientation="vertical"
    android:padding="14dp"
    android:background="@drawable/widget_bg">
    <TextView android:id="@+id/w_streak" android:layout_width="wrap_content" android:layout_height="wrap_content"
        android:textColor="#FFFFFF" android:textSize="30sp" android:textStyle="bold" />
    <TextView android:id="@+id/w_label" android:layout_width="wrap_content" android:layout_height="wrap_content"
        android:textColor="#B8D8CF" android:textSize="12sp" />
    <TextView android:id="@+id/w_poses" android:layout_width="match_parent" android:layout_height="wrap_content"
        android:layout_marginTop="8dp" android:maxLines="2" android:ellipsize="end"
        android:textColor="#FFFFFF" android:textSize="13sp" />
    <TextView android:id="@+id/w_status" android:layout_width="match_parent" android:layout_height="wrap_content"
        android:layout_marginTop="4dp" android:maxLines="2" android:ellipsize="end"
        android:textColor="#FFD28A" android:textSize="12sp" />
</LinearLayout>
''')

write(f'{MAIN}/res/drawable/widget_bg.xml', '''<?xml version="1.0" encoding="utf-8"?>
<shape xmlns:android="http://schemas.android.com/apk/res/android" android:shape="rectangle">
    <solid android:color="#1F3D36" />
    <corners android:radius="22dp" />
</shape>
''')

write(f'{MAIN}/res/xml/yoga_widget_info.xml', '''<?xml version="1.0" encoding="utf-8"?>
<appwidget-provider xmlns:android="http://schemas.android.com/apk/res/android"
    android:minWidth="180dp"
    android:minHeight="110dp"
    android:updatePeriodMillis="1800000"
    android:initialLayout="@layout/yoga_widget"
    android:resizeMode="horizontal|vertical"
    android:widgetCategory="home_screen" />
''')

# ── Манифест ──
mf = f'{MAIN}/AndroidManifest.xml'
s = open(mf, encoding='utf-8').read()
perms = '''<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
    <uses-permission android:name="android.permission.VIBRATE"/>
    <application'''
s = s.replace('<application', perms, 1)
receivers = '''<receiver android:name=".YogaWidget" android:exported="true">
            <intent-filter><action android:name="android.appwidget.action.APPWIDGET_UPDATE"/></intent-filter>
            <meta-data android:name="android.appwidget.provider" android:resource="@xml/yoga_widget_info"/>
        </receiver>
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
            </intent-filter>
        </receiver>
    </application>'''
s = s.replace('</application>', receivers, 1)
open(mf, 'w', encoding='utf-8').write(s)

# ── Gradle: minSdk 24 + desugaring для уведомлений ──
for name in ('build.gradle.kts', 'build.gradle'):
    g = f'{APP}/android/app/{name}'
    if not os.path.exists(g):
        continue
    s = open(g, encoding='utf-8').read()
    if name.endswith('.kts'):
        s = re.sub(r'minSdk\s*=\s*flutter\.minSdkVersion', 'minSdk = 24', s)
        s = s.replace('compileOptions {', 'compileOptions {\n        isCoreLibraryDesugaringEnabled = true', 1)
        s += '\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.0.4")\n}\n'
    else:
        s = re.sub(r'minSdkVersion\s+flutter\.minSdkVersion', 'minSdkVersion 24', s)
        s = s.replace('compileOptions {', 'compileOptions {\n        coreLibraryDesugaringEnabled true', 1)
        s += "\ndependencies {\n    coreLibraryDesugaring 'com.android.tools:desugar_jdk_libs:2.0.4'\n}\n"
    open(g, 'w', encoding='utf-8').write(s)
    break

print('patched')
