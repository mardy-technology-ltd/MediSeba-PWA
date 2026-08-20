import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import '../constants/app_constants.dart';
import 'offline_screen.dart';

/// ---------------------------------------------------------------------------
/// WEBVIEW SCREEN WITH MUTATION OBSERVER & HYBRID COMPOSITION
/// ---------------------------------------------------------------------------
class WebviewScreen extends StatefulWidget {
  const WebviewScreen({super.key});

  @override
  State<WebviewScreen> createState() => _WebviewScreenState();
}

class _WebviewScreenState extends State<WebviewScreen> {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _hasError = false;
  int _loadingProgress = 0;
  Timer? _loadingTimeoutTimer;
  Timer? _periodicOpacityTimer;

  void _launchExternal(String urlString) async {
    try {
      final Uri uri = Uri.parse(urlString);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      debugPrint('Error launching URL: $e');
    }
  }

  void _injectOpacityOverride() {
    try {
      _controller.runJavaScript('''
        (function() {
          function applyFix() {
            var styleId = 'mediseba-force-opacity-style';
            if (!document.getElementById(styleId)) {
              var style = document.createElement('style');
              style.id = styleId;
              style.innerHTML = 'html, body, div, h1, h2, h3, h4, p, span, section, main, header, footer, a, button, img, svg { opacity: 1 !important; transform: none !important; visibility: visible !important; filter: none !important; }';
              (document.head || document.documentElement).appendChild(style);
            }
            var all = document.querySelectorAll('*');
            for (var i = 0; i < all.length; i++) {
              var s = window.getComputedStyle(all[i]);
              if (s.opacity === '0' || all[i].style.opacity === '0') {
                all[i].style.setProperty('opacity', '1', 'important');
                all[i].style.setProperty('transform', 'none', 'important');
                all[i].style.setProperty('visibility', 'visible', 'important');
              }
            }
          }
          applyFix();
          if (!window.__medisebaObserver) {
            window.__medisebaObserver = new MutationObserver(function() {
              applyFix();
            });
            window.__medisebaObserver.observe(document.documentElement, {
              childList: true,
              subtree: true,
              attributes: true,
              attributeFilter: ['style', 'class']
            });
          }
        })();
      ''');
    } catch (e) {
      debugPrint('CSS opacity injection error: $e');
    }
  }

  @override
  void dispose() {
    _loadingTimeoutTimer?.cancel();
    _periodicOpacityTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();

    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      params = AndroidWebViewControllerCreationParams();
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final WebViewController controller =
        WebViewController.fromPlatformCreationParams(params);
    _controller = controller;

    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.white)
      ..setUserAgent(
          'Mozilla/5.0 (Linux; Android 11; SM-A205F Build/RP1A.200720.012; wv) AppleWebKit/537.36 (KHTML, like Gecko) Version/4.0 Chrome/122.0.6261.119 Mobile Safari/537.36')
      ..setOnConsoleMessage((JavaScriptConsoleMessage message) {
        debugPrint('JS Console [${message.level.name}]: ${message.message}');
      })
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (int progress) {
            if (progress > 25) {
              _injectOpacityOverride();
            }
            if (mounted) {
              setState(() {
                _loadingProgress = progress;
                _isLoading = progress < 100;
              });
            }
          },
          onPageStarted: (String url) {
            _loadingTimeoutTimer?.cancel();
            _periodicOpacityTimer?.cancel();

            _loadingTimeoutTimer = Timer(const Duration(seconds: 3), () {
              if (mounted && _isLoading) {
                setState(() {
                  _isLoading = false;
                });
              }
            });

            int attempts = 0;
            _periodicOpacityTimer =
                Timer.periodic(const Duration(milliseconds: 300), (timer) {
              attempts++;
              _injectOpacityOverride();
              if (attempts >= 10) {
                timer.cancel();
              }
            });

            if (mounted) {
              setState(() {
                _isLoading = true;
                _hasError = false;
                _loadingProgress = 10;
              });
            }
          },
          onPageFinished: (String url) {
            _loadingTimeoutTimer?.cancel();
            _injectOpacityOverride();
            if (mounted) {
              setState(() {
                _isLoading = false;
                _loadingProgress = 100;
              });
            }
          },
          onWebResourceError: (WebResourceError error) {
            debugPrint(
                'WebView Resource Error: ${error.errorCode} - ${error.description}');
            if (mounted && (error.isForMainFrame ?? true)) {
              setState(() {
                _hasError = true;
                _isLoading = false;
              });
            }
          },
          onNavigationRequest: (NavigationRequest request) {
            final String url = request.url;
            if (url.startsWith('tel:') ||
                url.startsWith('mailto:') ||
                url.startsWith('whatsapp:') ||
                url.startsWith('intent:') ||
                url.contains('play.google.com')) {
              _launchExternal(url);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
        ),
      );

    if (controller.platform is AndroidWebViewController) {
      final androidController =
          controller.platform as AndroidWebViewController;
      AndroidWebViewController.enableDebugging(true);
      androidController.setMediaPlaybackRequiresUserGesture(false);
      androidController.setOnPlatformPermissionRequest(
        (request) {
          request.grant();
        },
      );
    }

    controller.loadRequest(Uri.parse(AppConstants.initialWebUrl));
  }

  Future<bool> _onWillPop() async {
    if (await _controller.canGoBack()) {
      await _controller.goBack();
      return false;
    }
    return await _showExitConfirmationDialog() ?? false;
  }

  Future<bool?> _showExitConfirmationDialog() {
    return showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text(
          'অ্যাপ থেকে বের হতে চান?',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        content: const Text('আপনি কি নিশ্চিত যে মেডিসেবা অ্যাপ বন্ধ করতে চান?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text(
              'না',
              style: TextStyle(color: Colors.grey, fontWeight: FontWeight.bold),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppConstants.primaryColor,
              foregroundColor: Colors.white,
              shape:
                  RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: const Text('হ্যাঁ'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return OfflineScreen(
        onRetry: () {
          setState(() {
            _hasError = false;
            _isLoading = true;
          });
          _controller.reload();
        },
      );
    }

    Widget webViewWidget;
    if (WebViewPlatform.instance is AndroidWebViewPlatform) {
      webViewWidget = WebViewWidget.fromPlatformCreationParams(
        params: AndroidWebViewWidgetCreationParams(
          controller: _controller.platform,
          displayWithHybridComposition: true,
        ),
      );
    } else {
      webViewWidget = WebViewWidget(controller: _controller);
    }

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _onWillPop();
        if (shouldPop && context.mounted) {
          SystemNavigator.pop();
        }
      },
      child: Scaffold(
        backgroundColor: Colors.white,
        body: SafeArea(
          child: Stack(
            children: [
              webViewWidget,
              if (_isLoading)
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: SizedBox(
                    height: 3,
                    child: LinearProgressIndicator(
                      value: _loadingProgress / 100.0,
                      backgroundColor: Colors.grey[200],
                      color: AppConstants.primaryColor,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
