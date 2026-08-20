import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'offline_screen.dart';
import 'webview_screen.dart';

/// ---------------------------------------------------------------------------
/// MAIN SCREEN WITH CONNECTIVITY MONITOR
/// ---------------------------------------------------------------------------
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  bool _isOffline = false;
  late StreamSubscription<List<ConnectivityResult>> _connectivitySubscription;

  @override
  void initState() {
    super.initState();
    _checkInitialConnectivity();
    _connectivitySubscription = Connectivity().onConnectivityChanged.listen(
      (results) {
        _updateConnectionStatus(results);
      },
      onError: (e) {
        debugPrint('Connectivity listener error: $e');
      },
    );
  }

  Future<void> _checkInitialConnectivity() async {
    try {
      final results = await Connectivity().checkConnectivity();
      _updateConnectionStatus(results);
    } catch (e) {
      debugPrint('Connectivity check error: $e');
    }
  }

  void _updateConnectionStatus(List<ConnectivityResult> results) {
    final isNone =
        results.isEmpty || results.contains(ConnectivityResult.none);
    if (mounted) {
      setState(() {
        _isOffline = isNone;
      });
    }
  }

  @override
  void dispose() {
    _connectivitySubscription.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _isOffline
          ? OfflineScreen(onRetry: _checkInitialConnectivity)
          : const WebviewScreen(),
    );
  }
}
