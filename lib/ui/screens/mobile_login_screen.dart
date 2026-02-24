import 'package:flutter/material.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';

class MobileLoginScreen extends StatefulWidget {
  final bool isSpotify;
  const MobileLoginScreen({super.key, this.isSpotify = true});

  @override
  State<MobileLoginScreen> createState() => _MobileLoginScreenState();
}

class _MobileLoginScreenState extends State<MobileLoginScreen> {
  final GlobalKey webViewKey = GlobalKey();
  InAppWebViewController? webViewController;
  bool _isDone = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title:
              Text(widget.isSpotify ? "Spotify Login" : "YouTube Music Login")),
      body: InAppWebView(
        key: webViewKey,
        initialUrlRequest: URLRequest(
          url: WebUri(widget.isSpotify
              ? "https://accounts.spotify.com/en/login"
              : "https://music.youtube.com"),
        ),
        initialSettings: InAppWebViewSettings(
          userAgent:
              "Mozilla/5.0 (Linux; Android 10; Pixel 4) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/87.0.4280.101 Mobile Safari/537.36",
        ),
        onWebViewCreated: (controller) {
          webViewController = controller;
        },
        onLoadStop: (controller, url) async {
          if (_isDone) return;

          if (widget.isSpotify &&
              url != null &&
              url.toString().startsWith("https://accounts.spotify.com") &&
              url.toString().contains("/status")) {
            // Get all cookies from open.spotify.com as well
            final cookieManager = CookieManager.instance();

            // Get cookies from accounts.spotify.com
            final accountCookies = await cookieManager.getCookies(url: url);

            // Also get cookies from open.spotify.com (sp_t is often set here)
            final openCookies = await cookieManager.getCookies(
                url: WebUri("https://open.spotify.com"));

            String? spDc;
            String? spT;

            // Search in account cookies
            for (var cookie in accountCookies) {
              if (cookie.name == "sp_dc") spDc = cookie.value;
              if (cookie.name == "sp_t") spT = cookie.value;
            }

            // Search in open.spotify cookies
            for (var cookie in openCookies) {
              if (cookie.name == "sp_dc" && spDc == null) spDc = cookie.value;
              if (cookie.name == "sp_t" && spT == null) spT = cookie.value;
            }

            print(
                "Cookies captured - sp_dc: ${spDc != null}, sp_t: ${spT != null}");

            if (spDc != null && mounted && !_isDone) {
              _isDone = true;
              // Return a map with both cookies
              Navigator.of(context).pop({
                'sp_dc': spDc,
                'sp_t': spT, // May be null if not captured
              });
            }
          } else if (!widget.isSpotify &&
              url != null &&
              url.toString().contains("music.youtube.com")) {
            final cookieManager = CookieManager.instance();

            // Get cookies for youtube
            final cookies = await cookieManager.getCookies(url: url);

            String? sapisid;
            String cookieString = "";

            for (var cookie in cookies) {
              cookieString += "${cookie.name}=${cookie.value}; ";
              if (cookie.name == "SAPISID") sapisid = cookie.value;
            }

            print(
                "Cookies captured - SAPISID: ${sapisid != null}, All cookies length: ${cookieString.length}");

            // Login is successful if we have SAPISID
            if (sapisid != null && mounted && !_isDone) {
              _isDone = true;
              Navigator.of(context).pop({
                'sapisid': sapisid,
                'cookie_string': cookieString,
              });
            }
          }
        },
      ),
    );
  }
}
