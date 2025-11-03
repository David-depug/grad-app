package com.example.flutter_project_ready

import android.app.Activity
import android.app.AppOpsManager
import android.app.admin.DeviceAdminReceiver
import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.provider.Settings
import android.widget.Toast
import androidx.annotation.NonNull
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import android.os.Process
import android.util.Log
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import android.graphics.Color
import android.view.Gravity
import android.widget.LinearLayout
import android.widget.TextView
import android.app.usage.UsageStatsManager
import android.content.pm.PackageManager
import java.util.*

// يجب أن يتطابق اسم القناة مع القناة المحددة في main.dart
private const val CHANNEL = "com.appguard.native_calls"
private const val TAG = "AdminChecker"

// =======================================================================================
// === 🚨 كلاس النشاط التحذيري بملء الشاشة (Warning Activity) 🚨 ===
// =======================================================================================

/**
 * نشاط بسيط يظهر انذاراً بملء الشاشة ويغلق نفسه بعد 8 ثواني.
 * ملاحظة: يجب إضافة هذا النشاط إلى AndroidManifest.xml
 */
class WarningActivity : Activity() {

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)

        // إعدادات النافذة لجعلها بملء الشاشة ولتظهر فوق كل شيء آخر
        window.addFlags(
            WindowManager.LayoutParams.FLAG_SHOW_WHEN_LOCKED or
                    WindowManager.LayoutParams.FLAG_DISMISS_KEYGUARD or
                    WindowManager.LayoutParams.FLAG_TURN_SCREEN_ON
        )
        // إعدادات لجعلها بملء الشاشة حقاً
        window.setFlags(
            WindowManager.LayoutParams.FLAG_FULLSCREEN,
            WindowManager.LayoutParams.FLAG_FULLSCREEN
        )

        // إنشاء واجهة المستخدم برمجياً (لتظهر بأسرع وقت)
        val layout = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            setBackgroundColor(Color.parseColor("#E53935")) // لون خلفية أحمر
            layoutParams = LinearLayout.LayoutParams(
                LinearLayout.LayoutParams.MATCH_PARENT,
                LinearLayout.LayoutParams.MATCH_PARENT
            )
        }

        val textView = TextView(this).apply {
            text = "🛑 تم اكتشاف محاولة تعطيل الأمان!\nسيتم إغلاق هذا التحذير خلال 8 ثواني."
            textSize = 24f
            setTextColor(Color.WHITE)
            gravity = Gravity.CENTER
            setPadding(50, 50, 50, 50)
        }

        layout.addView(textView)
        setContentView(layout)

        // الغلق التلقائي بعد 8000 مللي ثانية (8 ثواني)
        Handler(Looper.getMainLooper()).postDelayed({
            finish()
        }, 8000)
    }
}

// =======================================================================================
// === كلاس استقبال مسؤول الجهاز (Device Admin Receiver) ===
// =======================================================================================

class AdminReceiver : DeviceAdminReceiver() {

    // *** الوظيفة الحاسمة: اعتراض محاولة تعطيل الصلاحية (الأقوى) ***
    override fun onDisableRequested(context: Context, intent: Intent): CharSequence? {
        // 1. تشغيل النشاط التحذيري بملء الشاشة
        try {
            val warningIntent = Intent(context, WarningActivity::class.java).apply {
                // تضمن فتح النشاط الجديد كلياً وفوق كل شيء
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            }
            context.startActivity(warningIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch WarningActivity: ${e.message}")
        }

        // 2. محاولة إعادة إطلاق التطبيق على الشاشة الرئيسية (الإخراج القسري الفوري)
        // هذا هو الحل الفعلي لمنع المستخدم من التفاعل مع أي شيء.
        try {
            val launchIntent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            // إضافة العلامات لضمان فتح النشاط الجديد ومسح النشاط القديم
            launchIntent?.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK)
            context.startActivity(launchIntent)
        } catch (e: Exception) {
            Log.e(TAG, "Failed to launch app after disable request: ${e.message}")
        }

        // 3. منع الإلغاء بإعادة نص (هذا يضمن أن التعطيل لن ينجح أبدًا)
        return "⛔CAN'T DESAPLE THIS OPTION!"
    }

    override fun onEnabled(context: Context, intent: Intent) {
        super.onEnabled(context, intent)
        Toast.makeText(context, "Device Admin Enabled!", Toast.LENGTH_SHORT).show()
    }

    override fun onDisabled(context: Context, intent: Intent) {
        super.onDisabled(context, intent)
        Toast.makeText(context, "Device Admin Disabled!", Toast.LENGTH_SHORT).show()
    }
}

// =======================================================================================
// === كلاس النشاط الرئيسي (MainActivity) ===
// =======================================================================================

class MainActivity: FlutterActivity() {

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).setMethodCallHandler {
                call, result ->
            when (call.method) {
                // 1. التحقق من صلاحية مسؤول الجهاز
                "isAdminActive" -> {
                    val isActive = checkDeviceAdminActive(this)
                    result.success(isActive)
                }
                // 2. طلب صلاحية مسؤول الجهاز (Anti-Uninstall)
                "requestAdminPermission" -> {
                    requestDeviceAdminPermission(this)
                    result.success(true)
                }
                // 3. طلب أذونات التتبع (Usage Stats)
                "requestUsagePermission" -> {
                    requestUsageAccessPermission(this)
                    result.success(true)
                }
                // 4. التحقق من حالة إذن Usage Stats (مطلوبة من Flutter)
                "hasUsagePermission" -> {
                    result.success(hasUsageAccessPermission(this))
                }
                // 5. جلب إحصائيات الاستخدام (مطلوبة من Flutter)
                "getUsageStats" -> {
                    try {
                        val usageStatsList = getUsageStats(this)
                        result.success(usageStatsList)
                    } catch (e: Exception) {
                        Log.e(TAG, "Error fetching usage stats: ${e.message}")
                        result.error("USAGE_ERROR", "Failed to retrieve usage stats.", e.message)
                    }
                }
                // 6. وظيفة الحظر (Placeholder)
                "blockApp" -> {
                    val appName = call.argument<String>("appName")
                    Toast.makeText(this, "Block logic initiated for: $appName (Service Required)", Toast.LENGTH_LONG).show()
                    result.success(true)
                }
                else -> {
                    result.notImplemented()
                }
            }
        }
    }

    // [وظائف التحقق من حالة النظام]

    // التحقق الفعلي من حالة تفعيل مسؤول الجهاز
    private fun checkDeviceAdminActive(context: Context): Boolean {
        val devicePolicyManager = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager
        val componentName = ComponentName(context, AdminReceiver::class.java)
        return devicePolicyManager.isAdminActive(componentName)
    }

    // توجيه المستخدم لصفحة تفعيل مسؤول الجهاز (Anti-Uninstall)
    private fun requestDeviceAdminPermission(context: Context) {
        try {
            val componentName = ComponentName(context, AdminReceiver::class.java)
            val devicePolicyManager = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as DevicePolicyManager

            if (!devicePolicyManager.isAdminActive(componentName)) {
                val intent = Intent(DevicePolicyManager.ACTION_ADD_DEVICE_ADMIN)
                intent.putExtra(DevicePolicyManager.EXTRA_DEVICE_ADMIN, componentName)
                intent.putExtra(DevicePolicyManager.EXTRA_ADD_EXPLANATION, "This permission prevents unauthorized uninstallation and tampering.")
                context.startActivity(intent)
            } else {
                Toast.makeText(context, "مسؤول الجهاز مفعل بالفعل.", Toast.LENGTH_SHORT).show()
            }
        } catch (e: Exception) {
            Log.e(TAG, "Failed to request device admin: ${e.message}")
            Toast.makeText(context, "فشل فتح إعدادات مسؤول الجهاز.", Toast.LENGTH_LONG).show()
        }
    }

    // طلب إذن الوصول إلى إحصائيات الاستخدام (Usage Stats)
    private fun requestUsageAccessPermission(context: Context) {
        if (!hasUsageAccessPermission(context)) {
            try {
                val intent = Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS)
                context.startActivity(intent)
            } catch (e: Exception) {
                Toast.makeText(context, "Cannot open Usage Access settings.", Toast.LENGTH_LONG).show()
            }
        } else {
            Toast.makeText(context, "Usage Access already granted.", Toast.LENGTH_SHORT).show()
        }
    }

    // التحقق الفعلي من حالة إذن الوصول إلى بيانات الاستخدام
    private fun hasUsageAccessPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
            val appOps = context.getSystemService(Context.APP_OPS_SERVICE) as AppOpsManager
            val mode = appOps.checkOpNoThrow(
                AppOpsManager.OPSTR_GET_USAGE_STATS,
                Process.myUid(),
                context.packageName
            )
            return mode == AppOpsManager.MODE_ALLOWED
        }
        return false
    }

    // جلب إحصائيات الاستخدام لآخر 24 ساعة
    private fun getUsageStats(context: Context): List<Map<String, Any>> {
        if (!hasUsageAccessPermission(context)) {
            return emptyList()
        }

        val usageStatsManager = context.getSystemService(Context.USAGE_STATS_SERVICE) as UsageStatsManager
        val packageManager = context.packageManager

        // جلب الإحصائيات لآخر 24 ساعة
        val calendar = Calendar.getInstance()
        val endTime = System.currentTimeMillis()
        calendar.add(Calendar.DAY_OF_YEAR, -1)
        val startTime = calendar.timeInMillis

        // استعلام للحصول على بيانات الاستخدام
        val stats = usageStatsManager.queryUsageStats(
            UsageStatsManager.INTERVAL_DAILY,
            startTime,
            endTime
        )

        val usageList = mutableListOf<Map<String, Any>>()

        stats?.filter { it.totalTimeInForeground > 0 }?.forEach { usageStats ->
            try {
                val packageName = usageStats.packageName
                // محاولة جلب اسم التطبيق
                val appInfo = packageManager.getApplicationInfo(packageName, 0)
                val appName = packageManager.getApplicationLabel(appInfo).toString()

                // تحويل الوقت من مللي ثانية إلى ثواني
                val totalTimeInSeconds = (usageStats.totalTimeInForeground / 1000).toInt()

                // تجهيز الخريطة للإرسال إلى Flutter
                val usageMap = mapOf(
                    "appName" to appName,
                    "packageName" to packageName,
                    "totalTimeInSeconds" to totalTimeInSeconds
                )
                usageList.add(usageMap)
            } catch (e: PackageManager.NameNotFoundException) {
                // تجاهل التطبيقات التي لا يمكن العثور على اسمها (مثل بعض تطبيقات النظام)
                Log.w(TAG, "Package not found: ${usageStats.packageName}")
            }
        }

        // يتم فرز القائمة حسب وقت الاستخدام تنازلياً
        return usageList.sortedByDescending { it["totalTimeInSeconds"] as Int }
    }
}