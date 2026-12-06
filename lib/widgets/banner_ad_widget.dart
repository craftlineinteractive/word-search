import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import '../services/ad_manager.dart';

class BannerAdWidget extends StatefulWidget {
  const BannerAdWidget({super.key});

  @override
  State<BannerAdWidget> createState() => _BannerAdWidgetState();
}

class _BannerAdWidgetState extends State<BannerAdWidget> {
  BannerAd? _bannerAd;
  bool _isAdLoaded = false;
  bool _isLoading = false;
  bool _didInit = false;
  Timer? _retryTimer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didInit) {
      _didInit = true;
      _initBanner();
    }
  }

  void _initBanner() {
    if (AdManager.instance.isAdsRemoved) return;

    final preloaded = AdManager.instance.takePreloadedBanner();
    if (preloaded != null) {
      _bannerAd = preloaded;
      _isAdLoaded = true;
      _isLoading = false;
      return;
    }

    AdManager.instance.bannerReadyNotifier.addListener(_onPreloadedBannerReady);
    AdManager.instance.bannerStateNotifier.addListener(_onBannerManagerStateChanged);
    if (AdManager.instance.isBannerLoading) {
      _isLoading = true;
    } else {
      _loadBannerAd();
    }
  }

  void _onBannerManagerStateChanged() {
    if (!mounted || _isAdLoaded || AdManager.instance.isAdsRemoved) return;
    if (AdManager.instance.isBannerReady) {
      _onPreloadedBannerReady();
      return;
    }
    if (!AdManager.instance.isBannerLoading && !_isLoading) {
      _loadBannerAd();
    }
  }

  void _onPreloadedBannerReady() {
    if (!mounted || _isAdLoaded || AdManager.instance.isAdsRemoved) return;
    final preloaded = AdManager.instance.takePreloadedBanner();
    if (preloaded != null) {
      _retryTimer?.cancel();
      _isLoading = false;
      AdManager.instance.bannerReadyNotifier.removeListener(_onPreloadedBannerReady);
      AdManager.instance.bannerStateNotifier.removeListener(_onBannerManagerStateChanged);
      _bannerAd?.dispose();
      setState(() {
        _bannerAd = preloaded;
        _isAdLoaded = true;
      });
    }
  }

  Future<void> _loadBannerAd() async {
    if (!mounted || AdManager.instance.isAdsRemoved || _isAdLoaded || _isLoading) return;

    final unitId = AdManager.instance.bannerAdUnitId;
    _retryTimer?.cancel();
    _bannerAd?.dispose();
    _bannerAd = null;
    _isLoading = true;

    final int? screenWidth = (mounted && AdManager.instance.isInitialized)
        ? MediaQuery.sizeOf(context).width.truncate()
        : null;
    final AdSize adSize = AdManager.instance.isInitialized
        ? await AdManager.instance.getFullWidthBannerSize(screenWidth)
        : AdSize.banner;

    if (!mounted || AdManager.instance.isAdsRemoved || _isAdLoaded) {
      _isLoading = false;
      return;
    }

    _bannerAd = BannerAd(
      adUnitId: unitId,
      size: adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          _isLoading = false;
          AdManager.instance.bannerReadyNotifier.removeListener(_onPreloadedBannerReady);
          AdManager.instance.bannerStateNotifier.removeListener(_onBannerManagerStateChanged);
          if (mounted) {
            setState(() {
              _isAdLoaded = true;
            });
          } else {
            ad.dispose();
          }
        },
        onAdFailedToLoad: (ad, error) {
          _isLoading = false;
          ad.dispose();
          debugPrint('BannerAd failed ($unitId): ${error.message} (code ${error.code})');
          if (mounted) {
            setState(() {
              _bannerAd = null;
              _isAdLoaded = false;
            });
            if (AdManager.instance.isInitialized && !AdManager.instance.isAdsRemoved) {
              _retryTimer = Timer(const Duration(seconds: 15), _loadBannerAd);
            }
          }
        },
      ),
    )..load();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    AdManager.instance.bannerReadyNotifier.removeListener(_onPreloadedBannerReady);
    AdManager.instance.bannerStateNotifier.removeListener(_onBannerManagerStateChanged);
    _bannerAd?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AdManager.instance.isAdsRemoved) {
      return const SizedBox.shrink();
    }

    if (!_isAdLoaded || _bannerAd == null) {
      if (!AdManager.instance.isInitialized) {
        return const SizedBox(
          height: 50,
          width: double.infinity,
          child: Center(
            child: Text(
              'AD SPACE RESERVED',
              style: TextStyle(
                fontFamily: 'Fredoka',
                color: Color(0xFF64748B),
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.2,
              ),
            ),
          ),
        );
      }
      return const SizedBox.shrink();
    }

    return SizedBox(
      width: double.infinity,
      height: _bannerAd!.size.height.toDouble(),
      child: Center(
        child: SizedBox(
          width: _bannerAd!.size.width.toDouble(),
          height: _bannerAd!.size.height.toDouble(),
          child: AdWidget(ad: _bannerAd!),
        ),
      ),
    );
  }
}
