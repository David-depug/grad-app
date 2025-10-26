// This file contains the complete Flutter UI, authentication flow (placeholder),
// and logic to check for Device Administrator privileges (Anti-Uninstall) and Usage Stats.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'dart:math';

// 1. Define the MethodChannel name for communication with Kotlin/Android Native code
// MUST match the CHANNEL name in MainActivity.kt
const platform = MethodChannel('com.appguard.native_calls');

// Helper class for app usage data retrieved from Kotlin
class AppUsageData {
  final String appName;
  final String packageName;
  final int totalTimeInSeconds;

  AppUsageData({
    required this.appName,
    required this.packageName,
    required this.totalTimeInSeconds,
  });

  // Factory constructor to convert Map retrieved from Kotlin into AppUsageData object
  factory AppUsageData.fromJson(Map<String, dynamic> json) {
    return AppUsageData(
      appName: json['appName'] as String,
      packageName: json['packageName'] as String,
      totalTimeInSeconds: json['totalTimeInSeconds'] as int,
    );
  }
}

void main() {
  runApp(const MyApp());
}

// ----------------------------------------------------------------------
// --- Main Application Widget (Simplified) ---
// ----------------------------------------------------------------------
class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  // Flags to manage app state
  bool _isAdminActive = false;
  // تم تبسيط _isAuthenticated ليصبح true افتراضيًا بعد التحقق من حالة مسؤول الجهاز
  bool _isAuthenticated = true;
  bool _isChecking = true; // State for initial loading

  @override
  void initState() {
    super.initState();
    // Start initial checks
    _initialSetupCheck();
  }

  // Combine initial setup checks
  void _initialSetupCheck() async {
    // Give a short delay for the app to initialize the MethodChannel
    await Future.delayed(const Duration(milliseconds: 500));
    await _checkAdminStatus();
    if (mounted) {
      setState(() {
        _isChecking = false;
      });
    }
  }

  // Check the Device Admin status using the Kotlin channel
  Future<void> _checkAdminStatus() async {
    try {
      // Invoke the Kotlin method defined in MainActivity.kt
      final bool isActive = await platform.invokeMethod('isAdminActive');
      if (mounted) {
        setState(() {
          _isAdminActive = isActive;
          // في الوضع المبسط، إذا كان المسؤول مفعّلاً، نعتبر المستخدم مسجلاً دخوله
          _isAuthenticated = isActive;
        });
      }
    } on PlatformException catch (e) {
      debugPrint("NATIVE CALL FAILED: Admin Status Check failed: ${e.message}");
      if (mounted) {
        setState(() {
          _isAdminActive = false;
          _isAuthenticated = false;
        });
      }
    }
  }

  // Request the Device Admin permission from the user
  Future<void> _requestAdminPermission(BuildContext context) async {
    try {
      // Invoke the Kotlin function to open the Device Admin settings screen
      await platform.invokeMethod('requestAdminPermission');
      // After requesting, start checking the status frequently
      _startStatusPolling();
    } on PlatformException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to open Admin settings: ${e.message}')),
      );
    }
  }

  // Poll status periodically after permission is requested
  void _startStatusPolling() {
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        _checkAdminStatus();
        if (!_isAdminActive) {
          _startStatusPolling();
        }
      }
    });
  }

  // Request Usage Access permission from the user
  Future<void> _requestUsagePermission(BuildContext context) async {
    try {
      // استدعاء دالة Kotlin لفتح إعدادات Usage Access
      await platform.invokeMethod('requestUsagePermission');
    } on PlatformException catch (e) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to open Usage Access settings: ${e.message}')),
      );
    }
  }

  // --- Routing based on state ---
  @override
  Widget build(BuildContext context) {
    Widget homeScreen;

    if (_isChecking) {
      // Show loading screen during initial check
      homeScreen = const Scaffold(body: Center(child: CircularProgressIndicator()));
    } else if (!_isAdminActive) {
      // 1. If Admin Access is not active, force the user to grant permission
      homeScreen = AdminWarningScreen(
        onEnable: () => _requestAdminPermission(context),
        onCheckStatus: _checkAdminStatus,
      );
    } else {
      // 2. If Admin Access is active, show the Main Dashboard directly
      homeScreen = const MainDashboardScreen();
    }

    return MaterialApp(
      title: 'App Guard Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        primaryColor: Colors.blueAccent,
        hintColor: Colors.blueAccent,
        scaffoldBackgroundColor: const Color(0xFF000000), // Pure Black for security aesthetic
        appBarTheme: const AppBarTheme(backgroundColor: Colors.black, elevation: 0),
        textTheme: Theme.of(context).textTheme.apply(bodyColor: Colors.white),
        // Define input decoration theme for light forms
        inputDecorationTheme: const InputDecorationTheme(
          filled: true,
          fillColor: Colors.white,
          labelStyle: TextStyle(color: Colors.grey),
          border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(8)), borderSide: BorderSide.none),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(8)), borderSide: BorderSide(color: Colors.blue)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(8)), borderSide: BorderSide(color: Colors.grey, width: 0.5)),
          contentPadding: EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        ),
      ),
      home: homeScreen,
      // تم حذف /login و /signup من الـ routes
      routes: {
        '/dashboard': (context) => const MainDashboardScreen(),
      },
    );
  }
}

// ----------------------------------------------------------------------
// --- 1. Admin Warning Screen (FORCED ENTRY) ---
// ----------------------------------------------------------------------
class AdminWarningScreen extends StatelessWidget {
  final VoidCallback onEnable;
  final VoidCallback onCheckStatus;
  const AdminWarningScreen({super.key, required this.onEnable, required this.onCheckStatus});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              const Icon(Icons.security, color: Colors.redAccent, size: 80),
              const SizedBox(height: 20),
              const Text(
                'Admin Access Required',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              const Text(
                'This permission prevents unauthorized uninstallation of the app, ensuring your protection settings remain active.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70),
              ),
              const SizedBox(height: 40),
              ElevatedButton.icon(
                onPressed: onEnable,
                icon: const Icon(Icons.verified_user),
                label: const Text('Enable Admin Access'),
                style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.redAccent,
                    foregroundColor: Colors.white,
                    minimumSize: const Size(double.infinity, 50),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              ),
              const SizedBox(height: 20),
              TextButton(
                onPressed: onCheckStatus,
                child: const Text('Check Status Again', style: TextStyle(color: Colors.blueAccent)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ----------------------------------------------------------------------
// --- 2. Main Dashboard Screen (App Usage UI Placeholder) ---
// ----------------------------------------------------------------------
class MainDashboardScreen extends StatefulWidget {
  const MainDashboardScreen({super.key});

  @override
  State<MainDashboardScreen> createState() => _MainDashboardScreenState();
}

class _MainDashboardScreenState extends State<MainDashboardScreen> {
  List<AppUsageData> usageData = [];
  bool isLoading = true;
  int totalScreenTime = 0;
  bool isUsagePermissionGranted = false;

  @override
  void initState() {
    super.initState();
    _checkAndLoadUsage();
  }

  // Check if Usage Access is granted and load data
  void _checkAndLoadUsage() async {
    // تحقق من صلاحية الاستخدام أولاً
    bool isGranted = await _checkUsagePermission();
    if (mounted) {
      setState(() {
        isUsagePermissionGranted = isGranted;
      });
      if (isGranted) {
        _loadUsageStats(); // إذا كانت مفعّلة، قم بتحميل الإحصائيات
      } else {
        setState(() {
          isLoading = false;
        });
      }
    }
  }

  // Check the actual Usage Access permission status via Kotlin
  Future<bool> _checkUsagePermission() async {
    try {
      // استدعاء دالة Kotlin: hasUsagePermission
      final bool isGranted = await platform.invokeMethod('hasUsagePermission');
      return isGranted;
    } on PlatformException catch (e) {
      debugPrint("Usage Permission Check failed: ${e.message}");
      return false;
    }
  }

  // Load app usage statistics from Kotlin
  void _loadUsageStats() async {
    setState(() {
      isLoading = true;
    });
    try {
      // استدعاء دالة Kotlin: getUsageStats
      final List<dynamic> rawData = await platform.invokeMethod('getUsageStats');
      final List<AppUsageData> loadedData = rawData
          .map((item) => AppUsageData.fromJson(Map<String, dynamic>.from(item)))
          .toList();

      totalScreenTime = loadedData.fold(0, (sum, item) => sum + item.totalTimeInSeconds);

      if (mounted) {
        setState(() {
          // يتم عرض أول 5 تطبيقات فقط في الواجهة
          usageData = loadedData.where((d) => d.totalTimeInSeconds > 0).toList()
            ..sort((a, b) => b.totalTimeInSeconds.compareTo(a.totalTimeInSeconds));
          isLoading = false;
        });
      }
    } on PlatformException catch (e) {
      debugPrint("Failed to load usage stats: ${e.message}");
      if (mounted) {
        setState(() {
          isLoading = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to load usage stats: ${e.message}')),
        );
      }
    }
  }

  // Helper function to format time (e.g., 3 hr 7 mins)
  String formatTime(int totalSeconds) {
    if (totalSeconds < 60) return '$totalSeconds secs';
    final int minutes = totalSeconds ~/ 60;
    final int hours = minutes ~/ 60;
    final int remainingMinutes = minutes % 60;
    // final int remainingSeconds = totalSeconds % 60; // لا نحتاجها حاليًا

    if (hours > 0) {
      return '${hours} hr ${remainingMinutes} mins';
    } else if (minutes > 0) {
      return '${minutes} mins';
    } else {
      return '$totalSeconds secs';
    }
  }

  @override
  Widget build(BuildContext context) {
    final _MyAppState? appState = context.findAncestorStateOfType<_MyAppState>();

    return Scaffold(
      backgroundColor: const Color(0xFF1A1A1A), // Dark, clean background
      appBar: AppBar(
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
        title: const Text('Screentime Analysis', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.grey),
            onPressed: _checkAndLoadUsage, // إعادة تحميل البيانات
          ),
          // تم حذف زر "Logout" لتبسيط البرنامج، يمكن إضافته لاحقًا إذا كان مطلوبًا
          // TextButton(
          //   onPressed: () {
          //     appState?.setState(() {
          //       appState._isAuthenticated = false; // ستعيدك لصفحة التحذير إذا كانت ميزة مسؤول الجهاز مفعلة
          //     });
          //   },
          //   child: const Text('Logout', style: TextStyle(color: Colors.redAccent)),
          // )
        ],
      ),
      body: isLoading
          ? const Center(child: CircularProgressIndicator())
          : !isUsagePermissionGranted
              ? Center(child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.lock_open, color: Colors.blueAccent, size: 60),
                    const SizedBox(height: 20),
                    const Text('Usage Access Required', style: TextStyle(fontSize: 20)),
                    const SizedBox(height: 10),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 40.0),
                      child: Text('Please grant "Usage Access" permission to view your screen time statistics.', textAlign: TextAlign.center, style: TextStyle(color: Colors.white70)),
                    ),
                    const SizedBox(height: 20),
                    ElevatedButton(
                      onPressed: () => appState?._requestUsagePermission(context),
                      style: ElevatedButton.styleFrom(backgroundColor: Colors.blueAccent),
                      child: const Text('Grant Access', style: TextStyle(color: Colors.white)),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: _checkAndLoadUsage,
                      child: const Text('Check Status Again', style: TextStyle(color: Colors.grey)),
                    ),
                  ],
                ))
              : ListView(
                  padding: const EdgeInsets.all(16.0),
                  children: [
                    // --- Circular Chart (Matching Image) ---
                    Center(
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          SizedBox(
                            width: 250,
                            height: 250,
                            child: usageData.isEmpty
                                ? const CircularProgressIndicator(value: 1.0, color: Colors.grey)
                                : CustomPaint(
                                    painter: CircularChartPainter(usageData, totalScreenTime),
                                  ),
                          ),
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Text('Screentime', style: TextStyle(color: Colors.grey, fontSize: 16)),
                              Text(
                                formatTime(totalScreenTime),
                                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.bold, color: Colors.white),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 30),
                    // --- Usage List ---
                    const Text('App Usage Breakdown (Past 24H)', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.white70)),
                    const SizedBox(height: 15),
                    ...usageData.take(5).map((data) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.grey.shade900,
                            borderRadius: BorderRadius.circular(15),
                          ),
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                          child: Row(
                            children: [
                              // Placeholder for App Icon
                              CircleAvatar(
                                radius: 18,
                                backgroundColor: _getColorForApp(data.appName),
                                child: Icon(_getIconForApp(data.appName), color: Colors.white, size: 20),
                              ),
                              const SizedBox(width: 15),
                              Expanded(
                                child: Text(
                                  data.appName,
                                  style: const TextStyle(fontSize: 16, color: Colors.white),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                formatTime(data.totalTimeInSeconds),
                                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.white),
                              ),
                              // Lock Icon Placeholder
                              IconButton(
                                icon: const Icon(Icons.lock_open, color: Colors.grey),
                                onPressed: () {
                                  // Placeholder for blocking logic
                                  // استدعاء دالة Kotlin لحظر التطبيق
                                  platform.invokeMethod('blockApp', {'appName': data.appName});
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ],
                ),
    );
  }

  // Placeholder functions for dynamic colors and icons
  Color _getColorForApp(String appName) {
    if (appName.contains('Instagram')) return Colors.blueAccent;
    if (appName.contains('YouTube')) return Colors.red;
    if (appName.contains('Chrome')) return Colors.orange;
    if (appName.contains('Discord')) return Colors.purple;
    if (appName.contains('Spotify')) return Colors.green;
    return Colors.teal;
  }

  IconData _getIconForApp(String appName) {
    if (appName.contains('Instagram')) return Icons.camera_alt;
    if (appName.contains('YouTube')) return Icons.play_arrow;
    if (appName.contains('Chrome')) return Icons.language;
    if (appName.contains('Discord')) return Icons.message;
    if (appName.contains('Spotify')) return Icons.music_note;
    return Icons.apps;
  }
}

// ----------------------------------------------------------------------
// --- Custom Painter for the Circular Chart ---
// ----------------------------------------------------------------------
class CircularChartPainter extends CustomPainter {
  final List<AppUsageData> usageData;
  final int totalTime;
  final List<Color> colors = [
    Colors.blueAccent,
    Colors.red,
    Colors.green,
    Colors.purple,
    Colors.orange,
    Colors.teal,
    Colors.pink
  ];

  CircularChartPainter(this.usageData, this.totalTime);

  @override
  void paint(Canvas canvas, Size size) {
    if (totalTime == 0) return;

    // Use Pi from dart:math
    double startAngle = -pi / 2; // Start from the top (-90 degrees)
    const double sweepAngle = 2 * pi; // 360 degrees
    const double strokeWidth = 25.0;

    // Draw the background circle
    final Paint backgroundPaint = Paint()
      ..color = Colors.white24
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.butt;

    canvas.drawCircle(Offset(size.width / 2, size.height / 2), size.width / 2, backgroundPaint);

    // Filter and sort data to display only top apps (matching the image behavior)
    final List<AppUsageData> sortedData = usageData.where((d) => d.totalTimeInSeconds > 0).toList()
      ..sort((a, b) => b.totalTimeInSeconds.compareTo(a.totalTimeInSeconds));

    // Draw segments for each app
    for (int i = 0; i < sortedData.take(5).length; i++) {
      final data = sortedData[i];
      final double fraction = data.totalTimeInSeconds / totalTime;
      final double segmentAngle = sweepAngle * fraction;

      final Paint segmentPaint = Paint()
        ..color = colors[i % colors.length]
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.butt;

      canvas.drawArc(
        Rect.fromCircle(center: Offset(size.width / 2, size.height / 2), radius: size.width / 2),
        startAngle,
        segmentAngle,
        false,
        segmentPaint,
      );

      // Draw small marker (optional, for aesthetics)
      // Final segment point to anchor the markers shown in the image
      final double endX = size.width / 2 + size.width / 2 * cos(startAngle); // FIX: Used cos() from dart:math
      final double endY = size.height / 2 + size.width / 2 * sin(startAngle); // FIX: Used sin() from dart:math

      canvas.drawCircle(Offset(endX, endY), 4, Paint()..color = segmentPaint.color);


      startAngle += segmentAngle;
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) {
    return true;
  }
}