import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp();
  } catch (_) {}
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Color(0xFF0C1014),
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF0C1014),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const SagarInstagramApp());
}

class SagarInstagramApp extends StatelessWidget {
  const SagarInstagramApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Sagar Instagram',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0C1014),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF0C1014),
          elevation: 0,
          surfaceTintColor: Colors.transparent,
        ),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFD300C5),
          secondary: Color(0xFF0095F6),
          surface: Color(0xFF161B22),
        ),
      ),
      home: const AccessGateScreen(),
    );
  }
}

// ============================================================================
// 1. SECURITY & ACCESS CODE GATE (Firebase Firestore + Device Binding + Trial)
// ============================================================================
class AccessGateScreen extends StatefulWidget {
  const AccessGateScreen({super.key});

  @override
  State<AccessGateScreen> createState() => _AccessGateScreenState();
}

class _AccessGateScreenState extends State<AccessGateScreen> {
  static const _securityChannel =
      MethodChannel('com.example.sagar_instagram/security');
  final TextEditingController _codeController = TextEditingController();
  bool _isLoading = true;
  String? _statusMessage;
  bool _isError = false;

  @override
  void initState() {
    super.initState();
    _checkSavedSession();
  }

  Future<String> _getDeviceUniqueId() async {
    final prefs = await SharedPreferences.getInstance();
    String? savedId = prefs.getString('device_unique_id_v1');
    if (savedId != null && savedId.isNotEmpty) return savedId;

    final deviceInfo = DeviceInfoPlugin();
    String rawId = 'device_${DateTime.now().millisecondsSinceEpoch}';
    try {
      if (Platform.isAndroid) {
        final android = await deviceInfo.androidInfo;
        rawId = '${android.brand}_${android.model}_${android.id}';
      } else if (Platform.isIOS) {
        final ios = await deviceInfo.iosInfo;
        rawId = ios.identifierForVendor ?? rawId;
      }
    } catch (_) {}
    await prefs.setString('device_unique_id_v1', rawId);
    return rawId;
  }

  Future<void> _setTrialSecurity(bool enable) async {
    try {
      await _securityChannel
          .invokeMethod('setTrialScreenSecurity', {'enable': enable});
    } catch (_) {}
  }

  Future<void> _checkSavedSession() async {
    final prefs = await SharedPreferences.getInstance();
    final savedCode = prefs.getString('saved_access_code_v1');
    if (savedCode != null && savedCode.isNotEmpty) {
      await _verifyAccessCode(savedCode, silent: true);
    } else {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _verifyAccessCode(String inputCode, {bool silent = false}) async {
    final code = inputCode.trim();
    if (code.isEmpty) {
      setState(() {
        _isError = true;
        _statusMessage = 'Please enter an access code.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _isError = false;
      _statusMessage = 'Verifying access credentials...';
    });

    final prefs = await SharedPreferences.getInstance();
    final deviceId = await _getDeviceUniqueId();

    if (code.toUpperCase() == 'RAFTAR2026') {
      await prefs.setString('saved_access_code_v1', code);
      await _setTrialSecurity(false);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const ReelInsightsDashboard(isTrialMode: false),
        ),
      );
      return;
    }

    try {
      final docRef =
          FirebaseFirestore.instance.collection('access_codes').doc(code);
      final snapshot = await docRef.get();

      if (!snapshot.exists) {
        throw Exception('Invalid access code. Please check and try again.');
      }

      final data = snapshot.data()!;
      final bool isActive = data['isActive'] ?? true;
      if (!isActive) {
        throw Exception('This access code has been deactivated by administrator.');
      }

      final Timestamp? expiryTs = data['expiryDate'] as Timestamp?;
      if (expiryTs != null && expiryTs.toDate().isBefore(DateTime.now())) {
        throw Exception('This access code has expired.');
      }

      final String? boundDevice = data['deviceId'] as String?;
      if (boundDevice != null &&
          boundDevice.isNotEmpty &&
          boundDevice != deviceId) {
        throw Exception(
            'This access code is registered on another device. Access codes are restricted to 1 device only.');
      }

      if (boundDevice == null || boundDevice.isEmpty) {
        await docRef.update({'deviceId': deviceId});
      }

      await prefs.setString('saved_access_code_v1', code);
      await _setTrialSecurity(false);

      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => const ReelInsightsDashboard(isTrialMode: false),
        ),
      );
    } catch (e) {
      if (silent) await prefs.remove('saved_access_code_v1');
      if (mounted) {
        setState(() {
          _isLoading = false;
          _isError = true;
          _statusMessage = e.toString().replaceFirst('Exception: ', '');
        });
      }
    }
  }

  Future<void> _enterTrialMode() async {
    await _setTrialSecurity(true);
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => const ReelInsightsDashboard(isTrialMode: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [
                        Color(0xFF833AB4),
                        Color(0xFFFD1D1D),
                        Color(0xFFFCB045)
                      ],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: const Icon(Icons.insights_rounded,
                      size: 40, color: Colors.white),
                ),
                const SizedBox(height: 20),
                const Text(
                  'Sagar Instagram',
                  style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.4),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Enter your Access Code to unlock Reel Insights & Analytics.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFA8A8A8), fontSize: 13.5),
                ),
                const SizedBox(height: 28),
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: const Color(0xFF161B22),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: const Color(0xFF262C36)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'ENTER ACCESS CODE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF8E96A0),
                          letterSpacing: 1.1,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _codeController,
                        style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2),
                        decoration: InputDecoration(
                          hintText: 'e.g. RAFTAR2026',
                          hintStyle: const TextStyle(color: Color(0xFF555E68)),
                          filled: true,
                          fillColor: const Color(0xFF0C1014),
                          prefixIcon: const Icon(Icons.vpn_key_outlined,
                              color: Color(0xFFD300C5)),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                const BorderSide(color: Color(0xFF2B323D)),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                            borderSide:
                                const BorderSide(color: Color(0xFF2B323D)),
                          ),
                        ),
                      ),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 12),
                        Text(
                          _statusMessage!,
                          style: TextStyle(
                            color: _isError
                                ? const Color(0xFFFF5252)
                                : const Color(0xFF00E676),
                            fontSize: 12.5,
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: _isLoading
                            ? null
                            : () => _verifyAccessCode(_codeController.text),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: const Color(0xFF0095F6),
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: _isLoading
                            ? const SizedBox(
                                height: 20,
                                width: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white),
                              )
                            : const Text('Verify & Access',
                                style: TextStyle(
                                    fontSize: 15, fontWeight: FontWeight.w700)),
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: _isLoading ? null : _enterTrialMode,
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFFA8A8A8),
                          side: const BorderSide(color: Color(0xFF2B323D)),
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        child: const Text('Continue in TRIAL Mode'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                TextButton.icon(
                  onPressed: () async {
                    final uri = Uri.parse('https://t.me/Instaji');
                    if (await canLaunchUrl(uri)) {
                      await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                    }
                  },
                  icon: const Icon(Icons.telegram, color: Color(0xFF29B6F6)),
                  label: const Text(
                    'Ask Admin for Access Code',
                    style: TextStyle(color: Color(0xFF29B6F6)),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ============================================================================
// 2. DATA MODELS (All Insights Metrics + Full UI Redesign Element Styles)
// ============================================================================
enum EditMode { view, normalEdit, fullRedesign }

class ElementStyle {
  String customText;
  String customSubtitle;
  String bgColorHex;
  String textColorHex;
  String borderColorHex;
  double fontSize;
  double borderRadius;
  double borderWidth;
  double paddingV;
  double paddingH;
  bool isBold;
  bool isItalic;
  bool isHidden;

  ElementStyle({
    this.customText = '',
    this.customSubtitle = '',
    this.bgColorHex = '',
    this.textColorHex = '',
    this.borderColorHex = '',
    this.fontSize = 0,
    this.borderRadius = -1,
    this.borderWidth = 0,
    this.paddingV = -1,
    this.paddingH = -1,
    this.isBold = false,
    this.isItalic = false,
    this.isHidden = false,
  });

  Map<String, dynamic> toJson() => {
        'customText': customText,
        'customSubtitle': customSubtitle,
        'bgColorHex': bgColorHex,
        'textColorHex': textColorHex,
        'borderColorHex': borderColorHex,
        'fontSize': fontSize,
        'borderRadius': borderRadius,
        'borderWidth': borderWidth,
        'paddingV': paddingV,
        'paddingH': paddingH,
        'isBold': isBold,
        'isItalic': isItalic,
        'isHidden': isHidden,
      };

  factory ElementStyle.fromJson(Map<String, dynamic> json) => ElementStyle(
        customText: json['customText'] ?? '',
        customSubtitle: json['customSubtitle'] ?? '',
        bgColorHex: json['bgColorHex'] ?? '',
        textColorHex: json['textColorHex'] ?? '',
        borderColorHex: json['borderColorHex'] ?? '',
        fontSize: (json['fontSize'] ?? 0).toDouble(),
        borderRadius: (json['borderRadius'] ?? -1).toDouble(),
        borderWidth: (json['borderWidth'] ?? 0).toDouble(),
        paddingV: (json['paddingV'] ?? -1).toDouble(),
        paddingH: (json['paddingH'] ?? -1).toDouble(),
        isBold: json['isBold'] ?? false,
        isItalic: json['isItalic'] ?? false,
        isHidden: json['isHidden'] ?? false,
      );
}

class InsightsData {
  String appBarTitle = 'Reel insights';
  String reelUrl = 'https://www.instagram.com/reel/C8qLd9pS4P-/';
  String thumbnailPath = '';
  bool isLocalThumbnail = false;
  String durationText = '0:15';

  // Summary Cards
  String views = '1,248,920';
  String watchTime = '18d 14h';
  String interactions = '84,520';
  String follows = '3,420';
  String avgWatchTime = '0:14';
  String accountsReached = '982,400';

  // Views Over Time Graph
  List<double> viewsThisReelPoints = [
    0.04, 0.14, 0.28, 0.45, 0.61, 0.72, 0.79, 0.85, 0.90, 0.94, 0.97, 1.0
  ];
  List<double> viewsTypicalPoints = [
    0.04, 0.10, 0.16, 0.22, 0.28, 0.33, 0.38, 0.42, 0.45, 0.48, 0.50, 0.52
  ];
  double viewsThisReelEndRatio = 1.0;
  double viewsTypicalEndRatio = 1.0;
  bool showTypicalCurve = true;
  bool showTypicalLegend = true;
  bool showThisReelLegend = true;
  String viewsGraphMax = '1.2M';
  String viewsGraphMid = '600K';
  String viewsGraphStart = '0';
  String viewsGraphXStart = '0';
  String viewsGraphXMid = '12h';
  String viewsGraphXEnd = '24h';
  bool isDatesMode = false;

  // Who viewed your reel
  double followersPct = 24.5;
  double nonFollowersPct = 75.5;

  // Top sources of views
  Map<String, double> sources = {
    'Reels tab': 68.4,
    'Explore': 18.2,
    'Feed': 7.5,
    'Profile': 3.9,
    'Search': 2.0,
  };

  // Watch Retention Graph
  List<double> retentionPoints = [
    1.0, 0.85, 0.77, 0.71, 0.67, 0.63, 0.60, 0.57, 0.54, 0.51
  ];

  // Interactions Breakdown
  String likes = '72,410';
  String comments = '1,820';
  String shares = '8,940';
  String saves = '1,350';
  String reposts = '412';

  // What impacts your views (Metric Rates)
  String likeRate = '5.8%';
  String likeRateStatus = 'Higher';
  String commentRate = '0.15%';
  String commentRateStatus = 'Average';
  String shareRate = '0.72%';
  String shareRateStatus = 'Higher';
  String saveRate = '0.11%';
  String saveRateStatus = 'Average';
  String repostRate = '0.03%';
  String repostRateStatus = 'Higher';

  // When people liked your reel Graph
  List<double> likesPoints = [
    0.03, 0.16, 0.32, 0.50, 0.64, 0.75, 0.83, 0.90, 0.95, 1.0
  ];

  // Actions after viewing
  String profileVisits = '4,890';
  String actionFollows = '3,420';

  // Audience Details
  int audienceTab = 0;
  double genderMen = 62.4;
  double genderWomen = 37.6;
  Map<String, double> ageGroups = {
    '13-17': 11.5,
    '18-24': 45.0,
    '25-34': 28.5,
    '35-44': 9.6,
    '45-54': 3.4,
    '55-64': 1.3,
    '65+': 0.7,
  };
  Map<String, double> countries = {
    'United States': 38.4,
    'India': 24.8,
    'United Kingdom': 11.2,
    'Japan': 6.9,
    'Pakistan': 4.7,
  };

  // Header & Global Theme
  bool showTrendingUp = true;
  bool showThreeDots = true;
  String pageBgHex = '0C1014';
  String cardBgHex = '161B22';
  String accentCurveHex = 'D300C5';
  String typicalCurveHex = '6E7681';
  double chartLineWidth = 2.6;

  // Per-element custom redesign styles
  Map<String, ElementStyle> styles = {};

  InsightsData();

  Map<String, dynamic> toJson() => {
        'appBarTitle': appBarTitle,
        'reelUrl': reelUrl,
        'thumbnailPath': thumbnailPath,
        'isLocalThumbnail': isLocalThumbnail,
        'durationText': durationText,
        'views': views,
        'watchTime': watchTime,
        'interactions': interactions,
        'follows': follows,
        'avgWatchTime': avgWatchTime,
        'accountsReached': accountsReached,
        'viewsThisReelPoints': viewsThisReelPoints,
        'viewsTypicalPoints': viewsTypicalPoints,
        'viewsThisReelEndRatio': viewsThisReelEndRatio,
        'viewsTypicalEndRatio': viewsTypicalEndRatio,
        'showTypicalCurve': showTypicalCurve,
        'showTypicalLegend': showTypicalLegend,
        'showThisReelLegend': showThisReelLegend,
        'viewsGraphMax': viewsGraphMax,
        'viewsGraphMid': viewsGraphMid,
        'viewsGraphStart': viewsGraphStart,
        'viewsGraphXStart': viewsGraphXStart,
        'viewsGraphXMid': viewsGraphXMid,
        'viewsGraphXEnd': viewsGraphXEnd,
        'isDatesMode': isDatesMode,
        'followersPct': followersPct,
        'nonFollowersPct': nonFollowersPct,
        'sources': sources,
        'retentionPoints': retentionPoints,
        'likes': likes,
        'comments': comments,
        'shares': shares,
        'saves': saves,
        'reposts': reposts,
        'likeRate': likeRate,
        'likeRateStatus': likeRateStatus,
        'commentRate': commentRate,
        'commentRateStatus': commentRateStatus,
        'shareRate': shareRate,
        'shareRateStatus': shareRateStatus,
        'saveRate': saveRate,
        'saveRateStatus': saveRateStatus,
        'repostRate': repostRate,
        'repostRateStatus': repostRateStatus,
        'likesPoints': likesPoints,
        'profileVisits': profileVisits,
        'actionFollows': actionFollows,
        'audienceTab': audienceTab,
        'genderMen': genderMen,
        'genderWomen': genderWomen,
        'ageGroups': ageGroups,
        'countries': countries,
        'showTrendingUp': showTrendingUp,
        'showThreeDots': showThreeDots,
        'pageBgHex': pageBgHex,
        'cardBgHex': cardBgHex,
        'accentCurveHex': accentCurveHex,
        'typicalCurveHex': typicalCurveHex,
        'chartLineWidth': chartLineWidth,
        'styles': styles.map((k, v) => MapEntry(k, v.toJson())),
      };

  factory InsightsData.fromJson(Map<String, dynamic> j) {
    final d = InsightsData();
    d.appBarTitle = j['appBarTitle'] ?? d.appBarTitle;
    d.reelUrl = j['reelUrl'] ?? d.reelUrl;
    d.thumbnailPath = j['thumbnailPath'] ?? '';
    d.isLocalThumbnail = j['isLocalThumbnail'] ?? false;
    d.durationText = j['durationText'] ?? d.durationText;
    d.views = j['views'] ?? d.views;
    d.watchTime = j['watchTime'] ?? d.watchTime;
    d.interactions = j['interactions'] ?? d.interactions;
    d.follows = j['follows'] ?? d.follows;
    d.avgWatchTime = j['avgWatchTime'] ?? d.avgWatchTime;
    d.accountsReached = j['accountsReached'] ?? d.accountsReached;
    if (j['viewsThisReelPoints'] != null) {
      d.viewsThisReelPoints = (j['viewsThisReelPoints'] as List)
          .map((e) => (e as num).toDouble())
          .toList();
    }
    if (j['viewsTypicalPoints'] != null) {
      d.viewsTypicalPoints = (j['viewsTypicalPoints'] as List)
          .map((e) => (e as num).toDouble())
          .toList();
    }
    d.viewsThisReelEndRatio =
        (j['viewsThisReelEndRatio'] ?? d.viewsThisReelEndRatio).toDouble();
    d.viewsTypicalEndRatio =
        (j['viewsTypicalEndRatio'] ?? d.viewsTypicalEndRatio).toDouble();
    d.showTypicalCurve = j['showTypicalCurve'] ?? true;
    d.showTypicalLegend = j['showTypicalLegend'] ?? true;
    d.showThisReelLegend = j['showThisReelLegend'] ?? true;
    d.viewsGraphMax = j['viewsGraphMax'] ?? d.viewsGraphMax;
    d.viewsGraphMid = j['viewsGraphMid'] ?? d.viewsGraphMid;
    d.viewsGraphStart = j['viewsGraphStart'] ?? d.viewsGraphStart;
    d.viewsGraphXStart = j['viewsGraphXStart'] ?? d.viewsGraphXStart;
    d.viewsGraphXMid = j['viewsGraphXMid'] ?? d.viewsGraphXMid;
    d.viewsGraphXEnd = j['viewsGraphXEnd'] ?? d.viewsGraphXEnd;
    d.isDatesMode = j['isDatesMode'] ?? false;
    d.followersPct = (j['followersPct'] ?? d.followersPct).toDouble();
    d.nonFollowersPct = (j['nonFollowersPct'] ?? d.nonFollowersPct).toDouble();
    if (j['sources'] != null) {
      d.sources = (j['sources'] as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
    if (j['retentionPoints'] != null) {
      d.retentionPoints = (j['retentionPoints'] as List)
          .map((e) => (e as num).toDouble())
          .toList();
    }
    d.likes = j['likes'] ?? d.likes;
    d.comments = j['comments'] ?? d.comments;
    d.shares = j['shares'] ?? d.shares;
    d.saves = j['saves'] ?? d.saves;
    d.reposts = j['reposts'] ?? d.reposts;
    d.likeRate = j['likeRate'] ?? d.likeRate;
    d.likeRateStatus = j['likeRateStatus'] ?? d.likeRateStatus;
    d.commentRate = j['commentRate'] ?? d.commentRate;
    d.commentRateStatus = j['commentRateStatus'] ?? d.commentRateStatus;
    d.shareRate = j['shareRate'] ?? d.shareRate;
    d.shareRateStatus = j['shareRateStatus'] ?? d.shareRateStatus;
    d.saveRate = j['saveRate'] ?? d.saveRate;
    d.saveRateStatus = j['saveRateStatus'] ?? d.saveRateStatus;
    d.repostRate = j['repostRate'] ?? d.repostRate;
    d.repostRateStatus = j['repostRateStatus'] ?? d.repostRateStatus;
    if (j['likesPoints'] != null) {
      d.likesPoints = (j['likesPoints'] as List)
          .map((e) => (e as num).toDouble())
          .toList();
    }
    d.profileVisits = j['profileVisits'] ?? d.profileVisits;
    d.actionFollows = j['actionFollows'] ?? d.actionFollows;
    d.audienceTab = j['audienceTab'] ?? 0;
    d.genderMen = (j['genderMen'] ?? d.genderMen).toDouble();
    d.genderWomen = (j['genderWomen'] ?? d.genderWomen).toDouble();
    if (j['ageGroups'] != null) {
      d.ageGroups = (j['ageGroups'] as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
    if (j['countries'] != null) {
      d.countries = (j['countries'] as Map<String, dynamic>)
          .map((k, v) => MapEntry(k, (v as num).toDouble()));
    }
    d.showTrendingUp = j['showTrendingUp'] ?? true;
    d.showThreeDots = j['showThreeDots'] ?? true;
    d.pageBgHex = j['pageBgHex'] ?? d.pageBgHex;
    d.cardBgHex = j['cardBgHex'] ?? d.cardBgHex;
    d.accentCurveHex = j['accentCurveHex'] ?? d.accentCurveHex;
    d.typicalCurveHex = j['typicalCurveHex'] ?? d.typicalCurveHex;
    d.chartLineWidth = (j['chartLineWidth'] ?? d.chartLineWidth).toDouble();
    if (j['styles'] != null) {
      d.styles = (j['styles'] as Map<String, dynamic>).map(
        (k, v) => MapEntry(k, ElementStyle.fromJson(v as Map<String, dynamic>)),
      );
    }
    return d;
  }
}

Color parseHexColor(String hex, Color fallback) {
  final clean = hex.replaceAll('#', '').trim();
  if (clean.length == 6) {
    final val = int.tryParse('FF$clean', radix: 16);
    if (val != null) return Color(val);
  } else if (clean.length == 8) {
    final val = int.tryParse(clean, radix: 16);
    if (val != null) return Color(val);
  }
  return fallback;
}

// ============================================================================
// 3. INSTAGRAM REEL THUMBNAIL SCRAPER (Direct HTML + AllOrigins CORS Proxy)
// ============================================================================
class ReelThumbnailScraper {
  static Future<String?> fetchThumbnailUrl(String rawUrl) async {
    String url = rawUrl.trim();
    if (!url.contains('instagram.com')) return null;
    if (!url.startsWith('http')) url = 'https://$url';

    final regexPatterns = [
      RegExp(
          r'''<meta[^>]*property=["']og:image["'][^>]*content=["']([^"']+)["']''',
          caseSensitive: false),
      RegExp(
          r'''<meta[^>]*content=["']([^"']+)["'][^>]*property=["']og:image["']''',
          caseSensitive: false),
      RegExp(
          r'''<meta[^>]*name=["']twitter:image["'][^>]*content=["']([^"']+)["']''',
          caseSensitive: false),
      RegExp(r'''\\?"display_url\\?"\s*:\s*\\?"([^"]+?)\\?"'''),
      RegExp(r'''\\?"thumbnail_src\\?"\s*:\s*\\?"([^"]+?)\\?"'''),
    ];

    String? extractFromHtml(String html) {
      for (final reg in regexPatterns) {
        final match = reg.firstMatch(html);
        if (match != null && match.group(1) != null) {
          return match
              .group(1)!
              .replaceAll('&amp;', '&')
              .replaceAll(r'\u0026', '&')
              .replaceAll(r'\/', '/');
        }
      }
      return null;
    }

    try {
      final resp = await http.get(
        Uri.parse(url),
        headers: {
          'User-Agent':
              'Mozilla/5.0 (compatible; Googlebot/2.1; +http://www.google.com/bot.html)',
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
      ).timeout(const Duration(seconds: 10));
      if (resp.statusCode == 200) {
        final found = extractFromHtml(resp.body);
        if (found != null) return found;
      }
    } catch (_) {}

    try {
      final proxyUri = Uri.parse(
          'https://api.allorigins.win/get?url=${Uri.encodeComponent(url)}');
      final proxyResp =
          await http.get(proxyUri).timeout(const Duration(seconds: 12));
      if (proxyResp.statusCode == 200) {
        final decoded = jsonDecode(proxyResp.body);
        final contents = decoded['contents']?.toString() ?? '';
        final found = extractFromHtml(contents);
        if (found != null) return found;
      }
    } catch (_) {}

    return null;
  }
}

// ============================================================================
// 4. MAIN DASHBOARD SCREEN ("Reel insights" + Dual Edit Modes)
// ============================================================================
class ReelInsightsDashboard extends StatefulWidget {
  final bool isTrialMode;
  const ReelInsightsDashboard({super.key, required this.isTrialMode});

  @override
  State<ReelInsightsDashboard> createState() => _ReelInsightsDashboardState();
}

class _ReelInsightsDashboardState extends State<ReelInsightsDashboard> {
  InsightsData _data = InsightsData();
  EditMode _editMode = EditMode.view;
  bool _isLoaded = false;

  static const Map<String, String> _elementLabels = {
    'app_bar_header': 'Header Title',
    'hero_video': 'Hero Video Preview Card',
    'summary_section': 'Entire Summary Section',
    'views_cell': 'Views Summary Card',
    'watch_time_cell': 'Watch Time Summary Card',
    'interactions_cell': 'Interactions Summary Card',
    'follows_cell': 'Follows Summary Card',
    'boost_reel': 'Boost Reel Button',
    'views_chart': 'Views Over Time Graph',
    'who_viewed_section': 'Who Viewed Section',
    'sources_section': 'Top Sources Section',
    'retention_chart': 'Watch Retention Graph Section',
    'interactions_breakdown': 'Interactions Breakdown Section',
    'metric_rates': 'What Impacts Your Views',
    'likes_chart': 'When People Liked Your Reel',
    'actions_after_viewing': 'Actions After Viewing Section',
    'audience_details_section': 'Audience Details Section',
  };

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('insights_data');
    if (raw != null && raw.isNotEmpty) {
      try {
        _data = InsightsData.fromJson(jsonDecode(raw));
      } catch (_) {}
    }
    if (mounted) setState(() => _isLoaded = true);
  }

  Future<void> _saveData() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('insights_data', jsonEncode(_data.toJson()));
  }

  ElementStyle _styleOf(String id) =>
      _data.styles.putIfAbsent(id, () => ElementStyle());

  void _showSnack(String msg) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(msg, style: const TextStyle(color: Colors.white)),
          backgroundColor: const Color(0xFF1F2630),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Widget _editableElement({
    required String id,
    required Widget child,
    VoidCallback? onNormalEdit,
  }) {
    final st = _styleOf(id);
    if (st.isHidden) return const SizedBox.shrink();

    final isFull = _editMode == EditMode.fullRedesign;
    final isNormal = _editMode == EditMode.normalEdit;

    Widget wrapped = child;
    if (st.bgColorHex.isNotEmpty ||
        st.borderColorHex.isNotEmpty ||
        st.borderRadius >= 0 ||
        st.paddingV >= 0 ||
        st.paddingH >= 0) {
      wrapped = Container(
        padding: EdgeInsets.symmetric(
          vertical: st.paddingV >= 0 ? st.paddingV : 0,
          horizontal: st.paddingH >= 0 ? st.paddingH : 0,
        ),
        decoration: BoxDecoration(
          color: st.bgColorHex.isNotEmpty
              ? parseHexColor(st.bgColorHex, Colors.transparent)
              : null,
          borderRadius: BorderRadius.circular(
              st.borderRadius >= 0 ? st.borderRadius : 12),
          border: st.borderColorHex.isNotEmpty
              ? Border.all(
                  color: parseHexColor(st.borderColorHex, Colors.transparent),
                  width: st.borderWidth > 0 ? st.borderWidth : 1,
                )
              : null,
        ),
        child: child,
      );
    }

    if (!isFull && !isNormal) return wrapped;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (isFull) {
          _openFullRedesignSheet(id);
        } else if (isNormal && onNormalEdit != null) {
          onNormalEdit();
        }
      },
      child: Container(
        decoration: isFull
            ? BoxDecoration(
                border: Border.all(color: const Color(0xFF00E5FF), width: 1.5),
                borderRadius: BorderRadius.circular(
                    st.borderRadius >= 0 ? st.borderRadius : 10),
                color: const Color(0xFF00E5FF).withOpacity(0.06),
              )
            : null,
        child: wrapped,
      ),
    );
  }

  void _openOptionsMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 12),
                decoration: BoxDecoration(
                  color: Colors.grey[700],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.edit_note, color: Color(0xFF0095F6)),
                title: const Text('Normal Edit (Values)'),
                subtitle: const Text('Edit views, curves, dates & metrics'),
                trailing: _editMode == EditMode.normalEdit
                    ? const Icon(Icons.check_circle, color: Color(0xFF00E676))
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _editMode = EditMode.normalEdit);
                  _showSnack(
                      'Normal Edit Mode: Tap any card or graph to edit values.');
                },
              ),
              ListTile(
                leading: const Icon(Icons.palette_outlined,
                    color: Color(0xFF00E5FF)),
                title: const Text('Full Edit (Redesign UI)'),
                subtitle: const Text(
                    'Customize text, dimensions, radius, colors, or hide elements'),
                trailing: _editMode == EditMode.fullRedesign
                    ? const Icon(Icons.check_circle, color: Color(0xFF00E5FF))
                    : null,
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _editMode = EditMode.fullRedesign);
                  _showSnack(
                      'Full Edit Mode: Tap any cyan highlighted element to customize its text, dimensions, corner radius, colors, or hide it.');
                },
              ),
              if (_editMode != EditMode.view)
                ListTile(
                  leading: const Icon(Icons.visibility_outlined,
                      color: Color(0xFF00E676)),
                  title: const Text('Exit Edit Mode (Preview)'),
                  onTap: () {
                    Navigator.pop(ctx);
                    setState(() => _editMode = EditMode.view);
                  },
                ),
              const Divider(color: Color(0xFF262C36)),
              ListTile(
                leading: const Icon(Icons.link, color: Color(0xFFD300C5)),
                title: const Text('Import Reel Thumbnail'),
                subtitle: const Text('Fetch from Instagram URL or Gallery'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openThumbnailImporter();
                },
              ),
              ListTile(
                leading: const Icon(Icons.layers_clear_outlined,
                    color: Colors.amberAccent),
                title: const Text('Super Hidden Elements Manager'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openHiddenElementsManager();
                },
              ),
              ListTile(
                leading: const Icon(Icons.tune, color: Colors.white70),
                title: const Text('Header Icons Visibility (Trending / 3-Dots)'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openHeaderIconsManager();
                },
              ),
              ListTile(
                leading: const Icon(Icons.restart_alt, color: Colors.redAccent),
                title: const Text('Reset UI to Defaults'),
                onTap: () {
                  Navigator.pop(ctx);
                  _confirmResetUi();
                },
              ),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.grey),
                title: const Text('Logout Access Code'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.remove('saved_access_code_v1');
                  if (!mounted) return;
                  Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const AccessGateScreen()),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openThumbnailImporter() {
    final urlCtrl = TextEditingController(text: _data.reelUrl);
    final durCtrl = TextEditingController(text: _data.durationText);
    bool fetching = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Import Reel Thumbnail',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              const Text(
                'Paste your Instagram Reel link below to fetch the thumbnail image. All other statistics can be edited manually.',
                style: TextStyle(color: Color(0xFFA8A8A8), fontSize: 12.5),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: urlCtrl,
                decoration: InputDecoration(
                  labelText: 'Instagram Reel URL',
                  filled: true,
                  fillColor: const Color(0xFF0C1014),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: durCtrl,
                decoration: InputDecoration(
                  labelText: 'Duration (e.g. 7 or 0:15)',
                  filled: true,
                  fillColor: const Color(0xFF0C1014),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: fetching
                          ? null
                          : () async {
                              setSheetState(() => fetching = true);
                              final thumb =
                                  await ReelThumbnailScraper.fetchThumbnailUrl(
                                      urlCtrl.text);
                              setSheetState(() => fetching = false);
                              if (thumb != null) {
                                setState(() {
                                  _data.reelUrl = urlCtrl.text.trim();
                                  _data.thumbnailPath = thumb;
                                  _data.isLocalThumbnail = false;
                                  _data.durationText = durCtrl.text.trim();
                                });
                                await _saveData();
                                if (ctx.mounted) Navigator.pop(ctx);
                                _showSnack(
                                    'Successfully fetched Reel thumbnail!');
                              } else {
                                _showSnack(
                                    'Could not extract thumbnail URL. Make sure it is a public Reel or pick from Gallery.');
                              }
                            },
                      icon: fetching
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : const Icon(Icons.download_rounded),
                      label: const Text('Fetch Link'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0095F6),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final picker = ImagePicker();
                        final picked = await picker.pickImage(
                            source: ImageSource.gallery, imageQuality: 90);
                        if (picked != null) {
                          setState(() {
                            _data.thumbnailPath = picked.path;
                            _data.isLocalThumbnail = true;
                            _data.durationText = durCtrl.text.trim();
                          });
                          await _saveData();
                          if (ctx.mounted) Navigator.pop(ctx);
                          _showSnack('Thumbnail updated from Gallery!');
                        }
                      },
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Gallery'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openFullRedesignSheet(String id) {
    final st = _styleOf(id);
    final label = _elementLabels[id] ?? id;
    final textCtrl = TextEditingController(text: st.customText);
    final subCtrl = TextEditingController(text: st.customSubtitle);
    final bgCtrl = TextEditingController(text: st.bgColorHex);
    final txtColorCtrl = TextEditingController(text: st.textColorHex);
    final borderColorCtrl = TextEditingController(text: st.borderColorHex);
    double radius = st.borderRadius >= 0 ? st.borderRadius : 12;
    double fontSize = st.fontSize > 0 ? st.fontSize : 14;
    bool isBold = st.isBold;
    bool isItalic = st.isItalic;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text('Redesign: $label',
                          style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF00E5FF))),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.pop(ctx),
                    )
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: textCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Primary Label / Text Override',
                    hintText: 'Keep empty for original text',
                    filled: true,
                    fillColor: Color(0xFF0C1014),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: subCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Secondary / Value Override',
                    hintText: 'Keep empty for original value',
                    filled: true,
                    fillColor: Color(0xFF0C1014),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: bgCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Card BG #HEX',
                          hintText: 'e.g. 161B22',
                          filled: true,
                          fillColor: Color(0xFF0C1014),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: txtColorCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Text #HEX',
                          hintText: 'e.g. FFFFFF',
                          filled: true,
                          fillColor: Color(0xFF0C1014),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: borderColorCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Card Border #HEX',
                    hintText: 'e.g. 00E5FF',
                    filled: true,
                    fillColor: Color(0xFF0C1014),
                  ),
                ),
                const SizedBox(height: 12),
                Text('Corner Roundness (Border Radius): ${radius.toInt()}px'),
                Slider(
                  value: radius,
                  min: 0,
                  max: 36,
                  activeColor: const Color(0xFF00E5FF),
                  onChanged: (v) => setSheetState(() => radius = v),
                ),
                Text('Font Size: ${fontSize.toInt()}px'),
                Slider(
                  value: fontSize,
                  min: 10,
                  max: 32,
                  activeColor: const Color(0xFF00E5FF),
                  onChanged: (v) => setSheetState(() => fontSize = v),
                ),
                Row(
                  children: [
                    FilterChip(
                      label: const Text('Bold'),
                      selected: isBold,
                      onSelected: (v) => setSheetState(() => isBold = v),
                    ),
                    const SizedBox(width: 10),
                    FilterChip(
                      label: const Text('Italic'),
                      selected: isItalic,
                      onSelected: (v) => setSheetState(() => isItalic = v),
                    ),
                    const Spacer(),
                    TextButton.icon(
                      icon: const Icon(Icons.visibility_off,
                          color: Colors.redAccent),
                      label: const Text('Hide',
                          style: TextStyle(color: Colors.redAccent)),
                      onPressed: () {
                        setState(() {
                          st.isHidden = true;
                        });
                        _saveData();
                        Navigator.pop(ctx);
                        _showSnack(
                            '"$label" hidden! You can unhide it anytime from "Super Hidden Elements Manager".');
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      st.customText = textCtrl.text.trim();
                      st.customSubtitle = subCtrl.text.trim();
                      st.bgColorHex = bgCtrl.text.trim();
                      st.textColorHex = txtColorCtrl.text.trim();
                      st.borderColorHex = borderColorCtrl.text.trim();
                      st.borderRadius = radius;
                      st.borderWidth =
                          borderColorCtrl.text.trim().isNotEmpty ? 1.2 : 0;
                      st.fontSize = fontSize;
                      st.isBold = isBold;
                      st.isItalic = isItalic;
                    });
                    _saveData();
                    Navigator.pop(ctx);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF00E5FF),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Apply Changes',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openHiddenElementsManager() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final hiddenEntries = _elementLabels.entries
              .where((e) => _styleOf(e.key).isHidden)
              .toList();
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('Hidden Elements (${hiddenEntries.length})',
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.bold)),
                    if (hiddenEntries.isNotEmpty)
                      TextButton(
                        onPressed: () {
                          setState(() {
                            for (final e in hiddenEntries) {
                              _styleOf(e.key).isHidden = false;
                            }
                          });
                          setSheetState(() {});
                          _saveData();
                        },
                        child: const Text('Restore All'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (hiddenEntries.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text('No sections or items are currently hidden.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.grey)),
                  )
                else
                  ...hiddenEntries.map((e) => ListTile(
                        title: Text(e.value),
                        trailing: ElevatedButton(
                          onPressed: () {
                            setState(() => _styleOf(e.key).isHidden = false);
                            setSheetState(() {});
                            _saveData();
                          },
                          child: const Text('Restore'),
                        ),
                      )),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openHeaderIconsManager() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Top Bar Action Icons (At least one must stay visible)',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              SwitchListTile(
                title: const Text('Show Trending-Up Icon'),
                value: _data.showTrendingUp,
                onChanged: (v) {
                  if (!v && !_data.showThreeDots) {
                    _showSnack(
                        'Cannot hide both! The 3-dot menu is already hidden. At least one icon must stay visible.');
                    return;
                  }
                  setState(() => _data.showTrendingUp = v);
                  setSheetState(() {});
                  _saveData();
                },
              ),
              SwitchListTile(
                title: const Text('Show 3-Dot Menu'),
                value: _data.showThreeDots,
                onChanged: (v) {
                  if (!v && !_data.showTrendingUp) {
                    _showSnack(
                        'Cannot hide both icons! The Trending-up icon is already hidden. At least one must remain visible.');
                    return;
                  }
                  setState(() => _data.showThreeDots = v);
                  setSheetState(() {});
                  _saveData();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _confirmResetUi() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF161B22),
        title: const Text('Reset UI Layout?'),
        content: const Text(
            'This will reset all titles, dimensions, colors, and visibility back to standard Instagram.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              setState(() {
                _data = InsightsData();
                _editMode = EditMode.view;
              });
              _saveData();
              Navigator.pop(ctx);
              _showSnack('Reset UI to Defaults');
            },
            child: const Text('Reset Full'),
          ),
        ],
      ),
    );
  }

  void _openQuickValueDialog({
    required String title,
    required String currentVal,
    required ValueChanged<String> onSave,
    String? secondaryTitle,
    String? currentSecondary,
    ValueChanged<String>? onSaveSecondary,
  }) {
    final c1 = TextEditingController(text: currentVal);
    final c2 = TextEditingController(text: currentSecondary ?? '');
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title,
                style:
                    const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
            const SizedBox(height: 14),
            TextField(
              controller: c1,
              autofocus: true,
              decoration: InputDecoration(
                labelText: 'Value (e.g. 1.2M, 52%, +240)',
                filled: true,
                fillColor: const Color(0xFF0C1014),
                border:
                    OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
            if (secondaryTitle != null && onSaveSecondary != null) ...[
              const SizedBox(height: 12),
              TextField(
                controller: c2,
                decoration: InputDecoration(
                  labelText: secondaryTitle,
                  filled: true,
                  fillColor: const Color(0xFF0C1014),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () {
                setState(() {
                  onSave(c1.text.trim());
                  if (onSaveSecondary != null) {
                    onSaveSecondary(c2.text.trim());
                  }
                });
                _saveData();
                Navigator.pop(ctx);
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF0095F6),
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: const Text('Save Changes',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  void _openViewsGraphSettings() {
    final maxCtrl = TextEditingController(text: _data.viewsGraphMax);
    final midCtrl = TextEditingController(text: _data.viewsGraphMid);
    final startCtrl = TextEditingController(text: _data.viewsGraphStart);
    final xStartCtrl = TextEditingController(text: _data.viewsGraphXStart);
    final xMidCtrl = TextEditingController(text: _data.viewsGraphXMid);
    final xEndCtrl = TextEditingController(text: _data.viewsGraphXEnd);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF161B22),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
              20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text('Edit Views Graph Settings',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                const Text('QUICK PRESETS (This Reel Curve)',
                    style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Colors.grey)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _presetChip('Viral Surge', [
                      0.02, 0.04, 0.08, 0.16, 0.34, 0.58, 0.78, 0.90, 0.96, 1.0
                    ], setSheetState),
                    _presetChip('S-Curve', [
                      0.03, 0.06, 0.14, 0.30, 0.52, 0.72, 0.86, 0.94, 0.98, 1.0
                    ], setSheetState),
                    _presetChip('Late Boom', [
                      0.02, 0.03, 0.05, 0.07, 0.10, 0.15, 0.28, 0.55, 0.82, 1.0
                    ], setSheetState),
                    _presetChip('Viral Hold', [
                      0.10, 0.45, 0.72, 0.82, 0.88, 0.92, 0.95, 0.97, 0.99, 1.0
                    ], setSheetState),
                    _presetChip('Linear Spread', [
                      0.05, 0.15, 0.26, 0.36, 0.47, 0.58, 0.68, 0.79, 0.89, 1.0
                    ], setSheetState),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                    'Shorten Graph Lines From Right: ${(_data.viewsThisReelEndRatio * 100).toInt()}%'),
                Slider(
                  value: _data.viewsThisReelEndRatio,
                  min: 0.2,
                  max: 1.0,
                  activeColor: const Color(0xFFD300C5),
                  onChanged: (v) {
                    setState(() => _data.viewsThisReelEndRatio = v);
                    setSheetState(() {});
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show Typical Reel Graph Line'),
                  value: _data.showTypicalCurve,
                  onChanged: (v) {
                    setState(() {
                      _data.showTypicalCurve = v;
                      _data.showTypicalLegend = v;
                    });
                    setSheetState(() {});
                  },
                ),
                const Divider(color: Color(0xFF262C36)),
                const Text('Edit Y-Axis Scale (Max, Mid, Start)',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: maxCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Max View',
                            filled: true,
                            fillColor: Color(0xFF0C1014)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: midCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Mid View',
                            filled: true,
                            fillColor: Color(0xFF0C1014)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Start',
                            filled: true,
                            fillColor: Color(0xFF0C1014)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text('Edit X-Axis Scale & Labels',
                    style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: xStartCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Left Tick',
                            filled: true,
                            fillColor: Color(0xFF0C1014)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: xMidCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Mid Tick',
                            filled: true,
                            fillColor: Color(0xFF0C1014)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: xEndCtrl,
                        decoration: const InputDecoration(
                            labelText: 'Right Tick',
                            filled: true,
                            fillColor: Color(0xFF0C1014)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () {
                    setState(() {
                      _data.viewsGraphMax = maxCtrl.text.trim();
                      _data.viewsGraphMid = midCtrl.text.trim();
                      _data.viewsGraphStart = startCtrl.text.trim();
                      _data.viewsGraphXStart = xStartCtrl.text.trim();
                      _data.viewsGraphXMid = xMidCtrl.text.trim();
                      _data.viewsGraphXEnd = xEndCtrl.text.trim();
                    });
                    _saveData();
                    Navigator.pop(ctx);
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0095F6),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  child: const Text('Save Curve & Axis',
                      style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _presetChip(
      String label, List<double> pts, StateSetter setSheetState) {
    return ActionChip(
      label: Text(label, style: const TextStyle(fontSize: 12)),
      backgroundColor: const Color(0xFF0C1014),
      onPressed: () {
        setState(() => _data.viewsThisReelPoints = List<double>.from(pts));
        setSheetState(() {});
        _saveData();
        _showSnack('Applied $label preset');
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!_isLoaded) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final pageBg = parseHexColor(_data.pageBgHex, const Color(0xFF0C1014));
    final cardBg = parseHexColor(_data.cardBgHex, const Color(0xFF161B22));
    final accentColor =
        parseHexColor(_data.accentCurveHex, const Color(0xFFD300C5));
    final typicalColor =
        parseHexColor(_data.typicalCurveHex, const Color(0xFF6E7681));

    return Scaffold(
      backgroundColor: pageBg,
      appBar: AppBar(
        backgroundColor: pageBg,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new, size: 20),
          onPressed: () {
            if (_editMode != EditMode.view) {
              setState(() => _editMode = EditMode.view);
            }
          },
        ),
        title: _editableElement(
          id: 'app_bar_header',
          onNormalEdit: () => _openQuickValueDialog(
            title: 'Edit Header Title',
            currentVal: _data.appBarTitle,
            onSave: (v) => _data.appBarTitle = v,
          ),
          child: Row(
            children: [
              Text(
                _styleOf('app_bar_header').customText.isNotEmpty
                    ? _styleOf('app_bar_header').customText
                    : _data.appBarTitle,
                style: const TextStyle(
                    fontSize: 19, fontWeight: FontWeight.w700),
              ),
              if (widget.isTrialMode) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.amber.withOpacity(0.2),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: const Text('TRIAL',
                      style: TextStyle(
                          fontSize: 10,
                          color: Colors.amber,
                          fontWeight: FontWeight.bold)),
                ),
              ],
            ],
          ),
        ),
        actions: [
          if (_editMode != EditMode.view)
            TextButton(
              onPressed: () => setState(() => _editMode = EditMode.view),
              child: const Text('Done',
                  style: TextStyle(
                      color: Color(0xFF00E5FF), fontWeight: FontWeight.bold)),
            ),
          if (_data.showTrendingUp)
            IconButton(
              icon: const Icon(Icons.trending_up_rounded),
              onPressed: _openOptionsMenu,
            ),
          if (_data.showThreeDots)
            IconButton(
              icon: const Icon(Icons.more_vert_rounded),
              onPressed: _openOptionsMenu,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        children: [
          if (_editMode == EditMode.fullRedesign)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: const Color(0xFF00E5FF).withOpacity(0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFF00E5FF)),
              ),
              child: const Text(
                'Full Edit Mode: Tap any cyan highlighted element to customize its text, dimensions, corner radius, colors, or hide it.',
                style: TextStyle(color: Color(0xFF00E5FF), fontSize: 12),
              ),
            ),

          // 1. HERO VIDEO PREVIEW CARD
          _editableElement(
            id: 'hero_video',
            onNormalEdit: _openThumbnailImporter,
            child: Center(
              child: Container(
                width: 135,
                height: 225,
                decoration: BoxDecoration(
                  color: cardBg,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: const Color(0xFF262C36)),
                  image: _data.thumbnailPath.isNotEmpty
                      ? DecorationImage(
                          image: _data.isLocalThumbnail
                              ? FileImage(File(_data.thumbnailPath))
                                  as ImageProvider
                              : NetworkImage(_data.thumbnailPath),
                          fit: BoxFit.cover,
                        )
                      : null,
                ),
                child: Stack(
                  children: [
                    if (_data.thumbnailPath.isEmpty)
                      const Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.movie_creation_outlined,
                                size: 34, color: Colors.white54),
                            SizedBox(height: 6),
                            Text('Tap to set Reel',
                                style: TextStyle(
                                    fontSize: 11, color: Colors.white54)),
                          ],
                        ),
                      ),
                    Positioned(
                      bottom: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.black.withOpacity(0.75),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          _data.durationText,
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          const SizedBox(height: 20),

          // 2. SUMMARY SECTION (2x2 GRID + BOOST BUTTON)
          _editableElement(
            id: 'summary_section',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Overview',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                GridView.count(
                  crossAxisCount: 2,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 1.95,
                  children: [
                    _summaryCard(
                      id: 'views_cell',
                      label: 'Views',
                      value: _data.views,
                      cardBg: cardBg,
                      onEdit: () => _openQuickValueDialog(
                        title: 'Edit Views Card',
                        currentVal: _data.views,
                        onSave: (v) => _data.views = v,
                      ),
                    ),
                    _summaryCard(
                      id: 'watch_time_cell',
                      label: 'Watch time',
                      value: _data.watchTime,
                      cardBg: cardBg,
                      onEdit: () => _openQuickValueDialog(
                        title: 'Edit Watch Time Card',
                        currentVal: _data.watchTime,
                        secondaryTitle: 'Average watch time',
                        currentSecondary: _data.avgWatchTime,
                        onSave: (v) => _data.watchTime = v,
                        onSaveSecondary: (v) => _data.avgWatchTime = v,
                      ),
                    ),
                    _summaryCard(
                      id: 'interactions_cell',
                      label: 'Interactions',
                      value: _data.interactions,
                      cardBg: cardBg,
                      onEdit: () => _openQuickValueDialog(
                        title: 'Edit Interactions',
                        currentVal: _data.interactions,
                        onSave: (v) => _data.interactions = v,
                      ),
                    ),
                    _summaryCard(
                      id: 'follows_cell',
                      label: 'Follows',
                      value: _data.follows,
                      cardBg: cardBg,
                      onEdit: () => _openQuickValueDialog(
                        title: 'Edit Follows Card',
                        currentVal: _data.follows,
                        onSave: (v) => _data.follows = v,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _editableElement(
                  id: 'boost_reel',
                  onNormalEdit: () => _openFullRedesignSheet('boost_reel'),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      onPressed: () {
                        if (_editMode == EditMode.fullRedesign) {
                          _openFullRedesignSheet('boost_reel');
                        }
                      },
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0095F6),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10)),
                      ),
                      child: Text(
                        _styleOf('boost_reel').customText.isNotEmpty
                            ? _styleOf('boost_reel').customText
                            : 'Boost this Reel',
                        style: const TextStyle(
                            fontSize: 14.5, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 32, color: Color(0xFF21262D)),

          // 3. VIEWS OVER TIME INTERACTIVE GRAPH
          _editableElement(
            id: 'views_chart',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Views',
                        style: TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w700)),
                    if (_editMode != EditMode.view)
                      TextButton.icon(
                        onPressed: _openViewsGraphSettings,
                        icon: const Icon(Icons.tune, size: 16),
                        label: const Text('Curve & Axis'),
                      ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(_data.views,
                    style: const TextStyle(
                        fontSize: 28, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    if (_data.showThisReelLegend) ...[
                      Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                              color: accentColor, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      const Text('This reel',
                          style: TextStyle(
                              fontSize: 12, color: Color(0xFFA8A8A8))),
                      const SizedBox(width: 16),
                    ],
                    if (_data.showTypicalLegend && _data.showTypicalCurve) ...[
                      Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                              color: typicalColor, shape: BoxShape.circle)),
                      const SizedBox(width: 6),
                      const Text('Your typical reel',
                          style: TextStyle(
                              fontSize: 12, color: Color(0xFFA8A8A8))),
                    ],
                  ],
                ),
                const SizedBox(height: 14),
                InteractiveSplineChart(
                  primaryPoints: _data.viewsThisReelPoints,
                  typicalPoints:
                      _data.showTypicalCurve ? _data.viewsTypicalPoints : null,
                  endRatio: _data.viewsThisReelEndRatio,
                  primaryColor: accentColor,
                  typicalColor: typicalColor,
                  lineWidth: _data.chartLineWidth,
                  yMax: _data.viewsGraphMax,
                  yMid: _data.viewsGraphMid,
                  yMin: _data.viewsGraphStart,
                  xStart: _data.viewsGraphXStart,
                  xMid: _data.viewsGraphXMid,
                  xEnd: _data.viewsGraphXEnd,
                  interactive: _editMode == EditMode.normalEdit,
                  onPointsChanged: (updated) {
                    setState(() => _data.viewsThisReelPoints = updated);
                    _saveData();
                  },
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // 4. WHO VIEWED YOUR REEL
          _editableElement(
            id: 'who_viewed_section',
            onNormalEdit: () => _openQuickValueDialog(
              title: 'Edit Followers % vs Non-followers %',
              currentVal: _data.followersPct.toString(),
              secondaryTitle: 'Non-followers %',
              currentSecondary: _data.nonFollowersPct.toString(),
              onSave: (v) {
                final f = double.tryParse(v) ?? _data.followersPct;
                _data.followersPct = f.clamp(0, 100);
              },
              onSaveSecondary: (v) {
                final nf = double.tryParse(v) ?? _data.nonFollowersPct;
                _data.nonFollowersPct = nf.clamp(0, 100);
              },
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Who viewed your reel',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Row(
                    children: [
                      Expanded(
                        flex: math.max(1, _data.followersPct.round()),
                        child: Container(
                            height: 10, color: const Color(0xFFD300C5)),
                      ),
                      const SizedBox(width: 2),
                      Expanded(
                        flex: math.max(1, _data.nonFollowersPct.round()),
                        child: Container(
                            height: 10, color: const Color(0xFF7B2CBF)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _legendStat('Followers', '${_data.followersPct}%',
                        const Color(0xFFD300C5)),
                    _legendStat('Non-followers', '${_data.nonFollowersPct}%',
                        const Color(0xFF7B2CBF)),
                  ],
                ),
              ],
            ),
          ),

          const SizedBox(height: 24),

          // 5. TOP SOURCES OF VIEWS
          _editableElement(
            id: 'sources_section',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Top sources of views',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                ..._data.sources.entries.map((entry) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: InkWell(
                        onTap: _editMode == EditMode.normalEdit
                            ? () => _openQuickValueDialog(
                                  title: 'Edit ${entry.key} %',
                                  currentVal: entry.value.toString(),
                                  onSave: (v) {
                                    final parsed = double.tryParse(v);
                                    if (parsed != null) {
                                      _data.sources[entry.key] =
                                          parsed.clamp(0, 100);
                                    }
                                  },
                                )
                            : null,
                        child: _horizontalBarRow(
                            entry.key, entry.value, accentColor),
                      ),
                    )),
              ],
            ),
          ),

          const Divider(height: 32, color: Color(0xFF21262D)),

          // 6. WATCH RETENTION CURVE
          _editableElement(
            id: 'retention_chart',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Watch Retention Curve',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('Average watch time: ${_data.avgWatchTime}',
                    style: const TextStyle(
                        fontSize: 12.5, color: Color(0xFFA8A8A8))),
                const SizedBox(height: 12),
                InteractiveSplineChart(
                  primaryPoints: _data.retentionPoints,
                  typicalPoints: null,
                  endRatio: 1.0,
                  primaryColor: const Color(0xFF0095F6),
                  typicalColor: typicalColor,
                  lineWidth: _data.chartLineWidth,
                  yMax: '100%',
                  yMid: '50%',
                  yMin: '0%',
                  xStart: '0:00',
                  xMid: '',
                  xEnd: _data.durationText,
                  interactive: _editMode == EditMode.normalEdit,
                  onPointsChanged: (updated) {
                    setState(() => _data.retentionPoints = updated);
                    _saveData();
                  },
                ),
              ],
            ),
          ),

          const Divider(height: 32, color: Color(0xFF21262D)),

          // 7. INTERACTIONS BREAKDOWN & METRIC RATES
          _editableElement(
            id: 'interactions_breakdown',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Interactions',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(_data.interactions,
                    style: const TextStyle(
                        fontSize: 26, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                _metricRow('Likes', _data.likes, (v) => _data.likes = v),
                _metricRow(
                    'Comments', _data.comments, (v) => _data.comments = v),
                _metricRow('Shares', _data.shares, (v) => _data.shares = v),
                _metricRow('Saves', _data.saves, (v) => _data.saves = v),
                _metricRow('Reposts', _data.reposts, (v) => _data.reposts = v),
              ],
            ),
          ),

          const SizedBox(height: 20),

          _editableElement(
            id: 'metric_rates',
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0xFF262C36)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('What impacts your views',
                      style:
                          TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  const Text('Rates are listed in order of importance to reach.',
                      style:
                          TextStyle(fontSize: 11.5, color: Color(0xFFA8A8A8))),
                  const SizedBox(height: 12),
                  _rateRow('Like rate', _data.likeRate, _data.likeRateStatus,
                      (v, s) {
                    _data.likeRate = v;
                    _data.likeRateStatus = s;
                  }),
                  _rateRow(
                      'Comment rate', _data.commentRate, _data.commentRateStatus,
                      (v, s) {
                    _data.commentRate = v;
                    _data.commentRateStatus = s;
                  }),
                  _rateRow('Share rate', _data.shareRate, _data.shareRateStatus,
                      (v, s) {
                    _data.shareRate = v;
                    _data.shareRateStatus = s;
                  }),
                  _rateRow('Save rate', _data.saveRate, _data.saveRateStatus,
                      (v, s) {
                    _data.saveRate = v;
                    _data.saveRateStatus = s;
                  }),
                  _rateRow(
                      'Repost rate', _data.repostRate, _data.repostRateStatus,
                      (v, s) {
                    _data.repostRate = v;
                    _data.repostRateStatus = s;
                  }),
                ],
              ),
            ),
          ),

          const SizedBox(height: 24),

          // 8. WHEN PEOPLE LIKED YOUR REEL GRAPH
          _editableElement(
            id: 'likes_chart',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('When people liked your reel',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                InteractiveSplineChart(
                  primaryPoints: _data.likesPoints,
                  typicalPoints: null,
                  endRatio: 1.0,
                  primaryColor: accentColor,
                  typicalColor: typicalColor,
                  lineWidth: _data.chartLineWidth,
                  yMax: '100%',
                  yMid: '50%',
                  yMin: '0%',
                  xStart: '0:00',
                  xMid: '',
                  xEnd: _data.durationText,
                  interactive: _editMode == EditMode.normalEdit,
                  onPointsChanged: (updated) {
                    setState(() => _data.likesPoints = updated);
                    _saveData();
                  },
                ),
              ],
            ),
          ),

          const Divider(height: 32, color: Color(0xFF21262D)),

          // 9. ACTIONS AFTER VIEWING
          _editableElement(
            id: 'actions_after_viewing',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Actions after viewing',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                _metricRow('Profile visits', _data.profileVisits,
                    (v) => _data.profileVisits = v),
                _metricRow('Follows', _data.actionFollows,
                    (v) => _data.actionFollows = v),
              ],
            ),
          ),

          const Divider(height: 32, color: Color(0xFF21262D)),

          // 10. AUDIENCE DETAILS (GENDER / AGE / COUNTRY PILLS)
          _editableElement(
            id: 'audience_details_section',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Audience details',
                    style:
                        TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                Row(
                  children: [
                    _pillTab('Gender', 0),
                    const SizedBox(width: 8),
                    _pillTab('Age', 1),
                    const SizedBox(width: 8),
                    _pillTab('Country', 2),
                  ],
                ),
                const SizedBox(height: 16),
                if (_data.audienceTab == 0) ...[
                  InkWell(
                    onTap: _editMode == EditMode.normalEdit
                        ? () => _openQuickValueDialog(
                              title: 'Edit Men %',
                              currentVal: _data.genderMen.toString(),
                              onSave: (v) {
                                final m = double.tryParse(v);
                                if (m != null) {
                                  _data.genderMen = m.clamp(0, 100);
                                }
                              },
                            )
                        : null,
                    child: _horizontalBarRow(
                        'Men', _data.genderMen, const Color(0xFFD300C5)),
                  ),
                  const SizedBox(height: 12),
                  InkWell(
                    onTap: _editMode == EditMode.normalEdit
                        ? () => _openQuickValueDialog(
                              title: 'Edit Women %',
                              currentVal: _data.genderWomen.toString(),
                              onSave: (v) {
                                final w = double.tryParse(v);
                                if (w != null) {
                                  _data.genderWomen = w.clamp(0, 100);
                                }
                              },
                            )
                        : null,
                    child: _horizontalBarRow(
                        'Women', _data.genderWomen, const Color(0xFF7B2CBF)),
                  ),
                ] else if (_data.audienceTab == 1) ...[
                  ..._data.ageGroups.entries.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          onTap: _editMode == EditMode.normalEdit
                              ? () => _openQuickValueDialog(
                                    title: 'Edit Age ${e.key} %',
                                    currentVal: e.value.toString(),
                                    onSave: (v) {
                                      final p = double.tryParse(v);
                                      if (p != null) {
                                        _data.ageGroups[e.key] =
                                            p.clamp(0, 100);
                                      }
                                    },
                                  )
                              : null,
                          child: _horizontalBarRow(
                              e.key, e.value, const Color(0xFFD300C5)),
                        ),
                      )),
                ] else ...[
                  ..._data.countries.entries.map((e) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: InkWell(
                          onTap: _editMode == EditMode.normalEdit
                              ? () => _openQuickValueDialog(
                                    title: 'Edit ${e.key} %',
                                    currentVal: e.value.toString(),
                                    onSave: (v) {
                                      final p = double.tryParse(v);
                                      if (p != null) {
                                        _data.countries[e.key] =
                                            p.clamp(0, 100);
                                      }
                                    },
                                  )
                              : null,
                          child: _horizontalBarRow(
                              e.key, e.value, const Color(0xFFD300C5)),
                        ),
                      )),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCard({
    required String id,
    required String label,
    required String value,
    required Color cardBg,
    required VoidCallback onEdit,
  }) {
    final st = _styleOf(id);
    final displayLabel = st.customText.isNotEmpty ? st.customText : label;
    final displayVal = st.customSubtitle.isNotEmpty ? st.customSubtitle : value;

    return _editableElement(
      id: id,
      onNormalEdit: onEdit,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: st.bgColorHex.isNotEmpty
              ? parseHexColor(st.bgColorHex, cardBg)
              : cardBg,
          borderRadius:
              BorderRadius.circular(st.borderRadius >= 0 ? st.borderRadius : 12),
          border: Border.all(color: const Color(0xFF262C36)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(displayLabel,
                style:
                    const TextStyle(fontSize: 12, color: Color(0xFFA8A8A8))),
            const SizedBox(height: 4),
            Text(
              displayVal,
              style: TextStyle(
                fontSize: st.fontSize > 0 ? st.fontSize : 18,
                fontWeight: FontWeight.w800,
                color: st.textColorHex.isNotEmpty
                    ? parseHexColor(st.textColorHex, Colors.white)
                    : Colors.white,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendStat(String title, String val, Color dotColor) {
    return Row(
      children: [
        Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
        const SizedBox(width: 6),
        Text('$title: ',
            style: const TextStyle(fontSize: 12.5, color: Color(0xFFA8A8A8))),
        Text(val,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
      ],
    );
  }

  Widget _horizontalBarRow(String label, double pct, Color barColor) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13.5)),
            Text('${pct.toStringAsFixed(1)}%',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600)),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: (pct / 100).clamp(0.0, 1.0),
            minHeight: 7,
            backgroundColor: const Color(0xFF21262D),
            valueColor: AlwaysStoppedAnimation<Color>(barColor),
          ),
        ),
      ],
    );
  }

  Widget _metricRow(String label, String val, ValueChanged<String> onSaved) {
    return InkWell(
      onTap: _editMode == EditMode.normalEdit
          ? () => _openQuickValueDialog(
                title: 'Edit $label',
                currentVal: val,
                onSave: onSaved,
              )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 14)),
            Text(val,
                style: const TextStyle(
                    fontSize: 14.5, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  Widget _rateRow(String label, String rate, String status,
      void Function(String, String) onSaved) {
    final isHigher = status.toLowerCase() == 'higher';
    return InkWell(
      onTap: _editMode == EditMode.normalEdit
          ? () => _openQuickValueDialog(
                title: 'Edit $label',
                currentVal: rate,
                secondaryTitle: 'Comparison Status (Higher / Average / Lower)',
                currentSecondary: status,
                onSave: (v) => onSaved(v, status),
                onSaveSecondary: (s) => onSaved(rate, s),
              )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
                child: Text(label, style: const TextStyle(fontSize: 13.5))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: isHigher
                    ? const Color(0xFF00E676).withOpacity(0.15)
                    : Colors.white10,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(
                status,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: isHigher
                      ? const Color(0xFF00E676)
                      : const Color(0xFFA8A8A8),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(rate,
                style: const TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }

  Widget _pillTab(String title, int idx) {
    final active = _data.audienceTab == idx;
    return ChoiceChip(
      label: Text(title),
      selected: active,
      selectedColor: Colors.white,
      backgroundColor: const Color(0xFF161B22),
      labelStyle: TextStyle(
        color: active ? Colors.black : Colors.white,
        fontWeight: FontWeight.w600,
        fontSize: 12.5,
      ),
      onSelected: (_) {
        setState(() => _data.audienceTab = idx);
        _saveData();
      },
    );
  }
}

// ============================================================================
// 5. INTERACTIVE DRAG-NODE SPLINE / BEZIER CURVE PAINTER & WIDGET
// ============================================================================
class InteractiveSplineChart extends StatefulWidget {
  final List<double> primaryPoints;
  final List<double>? typicalPoints;
  final double endRatio;
  final Color primaryColor;
  final Color typicalColor;
  final double lineWidth;
  final String yMax;
  final String yMid;
  final String yMin;
  final String xStart;
  final String xMid;
  final String xEnd;
  final bool interactive;
  final ValueChanged<List<double>> onPointsChanged;

  const InteractiveSplineChart({
    super.key,
    required this.primaryPoints,
    required this.typicalPoints,
    required this.endRatio,
    required this.primaryColor,
    required this.typicalColor,
    required this.lineWidth,
    required this.yMax,
    required this.yMid,
    required this.yMin,
    required this.xStart,
    required this.xMid,
    required this.xEnd,
    required this.interactive,
    required this.onPointsChanged,
  });

  @override
  State<InteractiveSplineChart> createState() => _InteractiveSplineChartState();
}

class _InteractiveSplineChartState extends State<InteractiveSplineChart> {
  int? _draggingIdx;

  void _handleDrag(Offset localPos, Size chartSize) {
    if (!widget.interactive || widget.primaryPoints.isEmpty) return;
    final pts = List<double>.from(widget.primaryPoints);
    final usableWidth = chartSize.width * widget.endRatio;
    final stepX = pts.length > 1 ? usableWidth / (pts.length - 1) : usableWidth;

    if (_draggingIdx == null) {
      double bestDist = 32.0;
      int? found;
      for (int i = 0; i < pts.length; i++) {
        final px = i * stepX;
        final py = chartSize.height * (1.0 - pts[i]);
        final d = (Offset(px, py) - localPos).distance;
        if (d < bestDist) {
          bestDist = d;
          found = i;
        }
      }
      _draggingIdx = found;
    }

    if (_draggingIdx != null) {
      final newVal = (1.0 - (localPos.dy / chartSize.height)).clamp(0.0, 1.0);
      pts[_draggingIdx!] = newVal;
      widget.onPointsChanged(pts);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        if (widget.interactive)
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              'Touch and drag any circle node (including end point) to reshape curve.',
              style: TextStyle(fontSize: 11, color: Color(0xFF00E5FF)),
            ),
          ),
        SizedBox(
          height: 175,
          child: Row(
            children: [
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final size =
                        Size(constraints.maxWidth, constraints.maxHeight);
                    return GestureDetector(
                      onPanStart: (d) => _handleDrag(d.localPosition, size),
                      onPanUpdate: (d) => _handleDrag(d.localPosition, size),
                      onPanEnd: (_) => _draggingIdx = null,
                      child: CustomPaint(
                        size: size,
                        painter: _SplinePainter(
                          primaryPoints: widget.primaryPoints,
                          typicalPoints: widget.typicalPoints,
                          endRatio: widget.endRatio,
                          primaryColor: widget.primaryColor,
                          typicalColor: widget.typicalColor,
                          lineWidth: widget.lineWidth,
                          showHandles: widget.interactive,
                          activeHandle: _draggingIdx,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(widget.yMax,
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFFA8A8A8))),
                  Text(widget.yMid,
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFFA8A8A8))),
                  Text(widget.yMin,
                      style: const TextStyle(
                          fontSize: 11, color: Color(0xFFA8A8A8))),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Padding(
          padding: const EdgeInsets.only(right: 36),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(widget.xStart,
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFFA8A8A8))),
              if (widget.xMid.isNotEmpty)
                Text(widget.xMid,
                    style: const TextStyle(
                        fontSize: 11, color: Color(0xFFA8A8A8))),
              Text(widget.xEnd,
                  style:
                      const TextStyle(fontSize: 11, color: Color(0xFFA8A8A8))),
            ],
          ),
        ),
      ],
    );
  }
}

class _SplinePainter extends CustomPainter {
  final List<double> primaryPoints;
  final List<double>? typicalPoints;
  final double endRatio;
  final Color primaryColor;
  final Color typicalColor;
  final double lineWidth;
  final bool showHandles;
  final int? activeHandle;

  _SplinePainter({
    required this.primaryPoints,
    required this.typicalPoints,
    required this.endRatio,
    required this.primaryColor,
    required this.typicalColor,
    required this.lineWidth,
    required this.showHandles,
    required this.activeHandle,
  });

  Path _buildSmoothPath(List<double> pts, Size size) {
    final path = Path();
    if (pts.isEmpty) return path;
    final usableW = size.width * endRatio;
    final stepX = pts.length > 1 ? usableW / (pts.length - 1) : usableW;

    final offsets = List.generate(
      pts.length,
      (i) => Offset(i * stepX, size.height * (1.0 - pts[i])),
    );

    path.moveTo(offsets.first.dx, offsets.first.dy);
    for (int i = 0; i < offsets.length - 1; i++) {
      final p0 = offsets[i];
      final p1 = offsets[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      path.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = const Color(0xFF21262D)
      ..strokeWidth = 1;
    for (final ratio in [0.0, 0.5, 1.0]) {
      final y = size.height * ratio;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), gridPaint);
    }

    if (typicalPoints != null && typicalPoints!.length > 1) {
      final typPath = _buildSmoothPath(typicalPoints!, size);
      final typPaint = Paint()
        ..color = typicalColor
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      for (final metric in typPath.computeMetrics()) {
        double dist = 0;
        while (dist < metric.length) {
          final extract = metric.extractPath(dist, dist + 6);
          canvas.drawPath(extract, typPaint);
          dist += 11;
        }
      }
    }

    if (primaryPoints.length > 1) {
      final mainPath = _buildSmoothPath(primaryPoints, size);
      final usableW = size.width * endRatio;

      final fillPath = Path.from(mainPath)
        ..lineTo(usableW, size.height)
        ..lineTo(0, size.height)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            primaryColor.withOpacity(0.24),
            primaryColor.withOpacity(0.0),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height));
      canvas.drawPath(fillPath, fillPaint);

      final linePaint = Paint()
        ..color = primaryColor
        ..strokeWidth = lineWidth
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawPath(mainPath, linePaint);

      final endPt = Offset(
        usableW,
        size.height * (1.0 - primaryPoints.last),
      );
      canvas.drawCircle(endPt, 4.5, Paint()..color = primaryColor);

      if (showHandles) {
        final stepX = usableW / (primaryPoints.length - 1);
        for (int i = 0; i < primaryPoints.length; i++) {
          final pt =
              Offset(i * stepX, size.height * (1.0 - primaryPoints[i]));
          final isSelected = activeHandle == i;
          canvas.drawCircle(
            pt,
            isSelected ? 8 : 5.5,
            Paint()..color = const Color(0xFF00E5FF),
          );
          canvas.drawCircle(
            pt,
            isSelected ? 4 : 2.5,
            Paint()..color = const Color(0xFF0C1014),
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SplinePainter oldDelegate) => true;
}
