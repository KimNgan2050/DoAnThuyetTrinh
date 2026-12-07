import 'package:flutter/material.dart';

import 'services/rtdetr_detector_service.dart';
import 'ui/screens/camera_scan_screen.dart';
import 'ui/screens/diary_screen.dart';
import 'ui/screens/gallery_detect_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FoodVisionApp());
}

class FoodVisionApp extends StatelessWidget {
  const FoodVisionApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Food Vision AI',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: const Color(0xFF10B981),
        useMaterial3: true,
      ),
      home: const HomeShell(),
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final RtdetrDetectorService _detector = RtdetrDetectorService();
  int _currentIndex = 0;
  int _diaryRefreshTick = 0;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _initDetector();
  }

  Future<void> _initDetector() async {
    await _detector.initialize();
    if (mounted) {
      setState(() => _ready = true);
    }
  }

  @override
  void dispose() {
    _detector.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final titles = [
      'Quét thực phẩm Real-time',
      'Nhận diện từ ảnh',
      'Nhật ký dinh dưỡng',
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(titles[_currentIndex]),
        actions: [
          if (!_ready)
            const Padding(
              padding: EdgeInsets.only(right: 16),
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
      body: IndexedStack(
        index: _currentIndex,
        children: [
          CameraScanScreen(
            detector: _detector,
            isActive: _currentIndex == 0,
            onDiaryUpdated: () => setState(() => _diaryRefreshTick++),
          ),
          GalleryDetectScreen(
            detector: _detector,
            onDiaryUpdated: () => setState(() => _diaryRefreshTick++),
          ),
          DiaryScreen(refreshTick: _diaryRefreshTick),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _currentIndex,
        onDestinationSelected: (idx) => setState(() => _currentIndex = idx),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.qr_code_scanner),
            label: 'Camera',
          ),
          NavigationDestination(
            icon: Icon(Icons.photo_library_outlined),
            label: 'Chọn ảnh',
          ),
          NavigationDestination(
            icon: Icon(Icons.restaurant_menu),
            label: 'Nhật ký',
          ),
        ],
      ),
    );
  }
}
