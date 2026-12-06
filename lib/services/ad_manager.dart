import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'sound_manager.dart';

class AdManager {
  static final AdManager instance = AdManager._internal();

  factory AdManager() => instance;

  AdManager._internal();

  // ==================== AD UNIT IDS ====================
  // Production AdMob IDs provided by user:
  static const String prodAppId = 'ca-app-pub-9274756665778143~5341916389';
  static const String prodBannerAdUnitId = 'ca-app-pub-9274756665778143/1314895679';
  static const String prodInterstitialAdUnitId = 'ca-app-pub-9274756665778143/6375650663';
  static const String prodRewardedAdUnitId = 'ca-app-pub-9274756665778143/6470274573';

  // Google Test Ad Unit IDs (used only in debug builds)
  static const String testBannerAdUnitId = 'ca-app-pub-3940256099942544/6300978111';
  static const String testInterstitialAdUnitId = 'ca-app-pub-3940256099942544/1033173712';
  static const String testRewardedAdUnitId = 'ca-app-pub-3940256099942544/5224354917';

  String get bannerAdUnitId => kDebugMode ? testBannerAdUnitId : prodBannerAdUnitId;
  String get interstitialAdUnitId => kDebugMode ? testInterstitialAdUnitId : prodInterstitialAdUnitId;
  String get rewardedAdUnitId => kDebugMode ? testRewardedAdUnitId : prodRewardedAdUnitId;

  bool _isInitialized = false;
  bool _isAdsRemoved = false;

  BannerAd? _preloadedBannerAd;
  bool _isBannerLoading = false;
  bool _isBannerReady = false;
  int _bannerRetryCount = 0;
  int _bannerWidth = 360;
  Timer? _bannerRetryTimer;
  final ValueNotifier<int> bannerReadyNotifier = ValueNotifier<int>(0);
  final ValueNotifier<int> bannerStateNotifier = ValueNotifier<int>(0);

  InterstitialAd? _interstitialAd;
  bool _isInterstitialLoading = false;
  int _interstitialRetryCount = 0;
  Timer? _interstitialRetryTimer;

  RewardedAd? _rewardedAd;
  bool _isRewardedLoading = false;
  int _rewardedRetryCount = 0;
  Timer? _rewardedRetryTimer;

  int _completedLevelsSinceLastAd = 0;
  static const int interstitialFrequency = 1; // Show interstitial on every completed level
  DateTime? _lastInterstitialShownTime;
  static const Duration minInterstitialInterval = Duration(seconds: 15);

  bool get isAdsRemoved => _isAdsRemoved;
  bool get isInitialized => _isInitialized;
  bool get isBannerReady => _isBannerReady && _preloadedBannerAd != null;
  bool get isBannerLoading => _isBannerLoading;
  bool get isRewardedAdReady => _rewardedAd != null;

  Future<void> init() async {
    try {
      final views = WidgetsBinding.instance.platformDispatcher.views;
      if (views.isNotEmpty) {
        final view = views.first;
        final logicalWidth = (view.physicalSize.width / view.devicePixelRatio).truncate();
        if (logicalWidth > 0) {
          _bannerWidth = logicalWidth;
        }
      }
    } catch (_) {}
    if (_isInitialized) return;
    try {
      await MobileAds.instance.initialize();
      _isInitialized = true;
      preloadBanner();
      preloadInterstitial();
      preloadRewarded();
    } catch (e) {
      debugPrint('AdManager init error: $e');
    }
  }

  void setAdsRemoved(bool removed) {
    _isAdsRemoved = removed;
    if (removed) {
      _bannerRetryTimer?.cancel();
      _interstitialRetryTimer?.cancel();
      _preloadedBannerAd?.dispose();
      _preloadedBannerAd = null;
      _isBannerReady = false;
      _isBannerLoading = false;
      _interstitialAd?.dispose();
      _interstitialAd = null;
      _isInterstitialLoading = false;
    } else if (_isInitialized) {
      preloadBanner();
      preloadInterstitial();
    }
  }

  // ==================== BANNER AD ====================

  Future<AdSize> getFullWidthBannerSize([int? widthOverride]) async {
    final targetWidth = (widthOverride != null && widthOverride > 0) ? widthOverride : _bannerWidth;
    try {
      final adaptive = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(targetWidth);
      if (adaptive != null) return adaptive;
    } catch (_) {}
    return AdSize.banner;
  }

  Future<void> preloadBanner({int? width}) async {
    if (width != null && width > 0) {
      _bannerWidth = width;
    }
    if (!_isInitialized || _isAdsRemoved || _isBannerLoading || _isBannerReady) return;

    _bannerRetryTimer?.cancel();
    _isBannerLoading = true;
    bannerStateNotifier.value++;
    final adSize = await getFullWidthBannerSize();
    if (!_isInitialized || _isAdsRemoved || _isBannerReady) {
      _isBannerLoading = false;
      bannerStateNotifier.value++;
      return;
    }

    final banner = BannerAd(
      adUnitId: bannerAdUnitId,
      size: adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (_isAdsRemoved) {
            ad.dispose();
            _isBannerLoading = false;
            bannerStateNotifier.value++;
            return;
          }
          _preloadedBannerAd = ad as BannerAd;
          _isBannerReady = true;
          _isBannerLoading = false;
          _bannerRetryCount = 0;
          bannerReadyNotifier.value++;
          bannerStateNotifier.value++;
        },
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          _preloadedBannerAd = null;
          _isBannerReady = false;
          _isBannerLoading = false;
          bannerStateNotifier.value++;
          debugPrint('Preload BannerAd failed ($bannerAdUnitId): ${error.message} (code ${error.code})');
          if (_bannerRetryCount < 2 && _isInitialized && !_isAdsRemoved) {
            _bannerRetryCount++;
            final delaySeconds = _bannerRetryCount == 1 ? 10 : 25;
            _bannerRetryTimer = Timer(Duration(seconds: delaySeconds), preloadBanner);
          }
        },
      ),
    );
    banner.load();
  }

  BannerAd? takePreloadedBanner() {
    if (_isAdsRemoved) return null;
    if (_isBannerReady && _preloadedBannerAd != null) {
      final ad = _preloadedBannerAd;
      _preloadedBannerAd = null;
      _isBannerReady = false;
      preloadBanner();
      return ad;
    }
    if (!_isBannerLoading && _isInitialized) {
      _bannerRetryCount = 0;
      preloadBanner();
    }
    return null;
  }

  BannerAd createBannerAd({
    required Function() onAdLoaded,
    required Function(LoadAdError error) onAdFailedToLoad,
  }) {
    return _buildBannerAd(
      unitId: bannerAdUnitId,
      onAdLoaded: onAdLoaded,
      onAdFailedToLoad: onAdFailedToLoad,
    );
  }

  BannerAd _buildBannerAd({
    required String unitId,
    required Function() onAdLoaded,
    required Function(LoadAdError error) onAdFailedToLoad,
  }) {
    return BannerAd(
      adUnitId: unitId,
      size: AdSize.banner,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) => onAdLoaded(),
        onAdFailedToLoad: (ad, error) {
          ad.dispose();
          onAdFailedToLoad(error);
        },
      ),
    );
  }

  // ==================== INTERSTITIAL AD ====================

  void preloadInterstitial() {
    if (!_isInitialized || _isAdsRemoved || _interstitialAd != null || _isInterstitialLoading) return;

    _interstitialRetryTimer?.cancel();
    final targetUnitId = interstitialAdUnitId;
    _isInterstitialLoading = true;
    InterstitialAd.load(
      adUnitId: targetUnitId,
      request: const AdRequest(),
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: (ad) {
          if (_isAdsRemoved) {
            ad.dispose();
            _isInterstitialLoading = false;
            return;
          }
          _interstitialAd = ad;
          _isInterstitialLoading = false;
          _interstitialRetryCount = 0;
          _setupInterstitialCallbacks(ad);
        },
        onAdFailedToLoad: (error) {
          _interstitialAd = null;
          _isInterstitialLoading = false;
          debugPrint('Interstitial failed with code ${error.code} ($targetUnitId)');
          if (_interstitialRetryCount < 3 && _isInitialized && !_isAdsRemoved) {
            _interstitialRetryCount++;
            _interstitialRetryTimer = Timer(Duration(seconds: 3 * _interstitialRetryCount), preloadInterstitial);
          }
        },
      ),
    );
  }

  void _setupInterstitialCallbacks(InterstitialAd ad) {
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (ad) {
        SoundManager.instance.setAdShowing(true);
      },
      onAdDismissedFullScreenContent: (ad) {
        SoundManager.instance.setAdShowing(false);
        ad.dispose();
        _interstitialAd = null;
        preloadInterstitial();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        SoundManager.instance.setAdShowing(false);
        ad.dispose();
        _interstitialAd = null;
        preloadInterstitial();
      },
    );
  }

  void _presentLoadedInterstitial({Function()? onAdClosed}) {
    final ad = _interstitialAd!;
    _completedLevelsSinceLastAd = 0;
    _lastInterstitialShownTime = DateTime.now();
    _interstitialAd = null;

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (ad) {
        SoundManager.instance.setAdShowing(true);
      },
      onAdDismissedFullScreenContent: (ad) {
        SoundManager.instance.setAdShowing(false);
        ad.dispose();
        preloadInterstitial();
        onAdClosed?.call();
      },
      onAdFailedToShowFullScreenContent: (ad, error) {
        SoundManager.instance.setAdShowing(false);
        ad.dispose();
        preloadInterstitial();
        onAdClosed?.call();
      },
    );
    ad.show();
  }

  /// Called after a level is completed. Shows an interstitial ad on every completed level subject to cooldown.
  void showInterstitialIfEligible({Function()? onAdClosed}) {
    if (_isAdsRemoved) {
      onAdClosed?.call();
      return;
    }

    _completedLevelsSinceLastAd++;
    final now = DateTime.now();
    final bool isCooldownElapsed = _lastInterstitialShownTime == null ||
        now.difference(_lastInterstitialShownTime!) >= minInterstitialInterval;

    if (_completedLevelsSinceLastAd >= interstitialFrequency && isCooldownElapsed) {
      if (_interstitialAd != null) {
        _presentLoadedInterstitial(onAdClosed: onAdClosed);
        return;
      } else {
        preloadInterstitial();
      }
    } else if (_interstitialAd == null && !_isInterstitialLoading) {
      preloadInterstitial();
    }
    onAdClosed?.call();
  }

  /// Shows a ready interstitial on screen transitions (starting a level, switching worlds) respecting cooldown.
  void showInterstitialNowIfReady({Function()? onAdClosed}) {
    if (_isAdsRemoved) {
      onAdClosed?.call();
      return;
    }

    final now = DateTime.now();
    final bool isCooldownElapsed = _lastInterstitialShownTime == null ||
        now.difference(_lastInterstitialShownTime!) >= minInterstitialInterval;

    if (isCooldownElapsed && _interstitialAd != null) {
      _presentLoadedInterstitial(onAdClosed: onAdClosed);
      return;
    }

    if (_interstitialAd == null && !_isInterstitialLoading) {
      preloadInterstitial();
    }
    onAdClosed?.call();
  }

  // ==================== REWARDED AD ====================

  void preloadRewarded() {
    if (!_isInitialized || _rewardedAd != null || _isRewardedLoading) return;

    _rewardedRetryTimer?.cancel();
    final targetUnitId = rewardedAdUnitId;
    _isRewardedLoading = true;
    RewardedAd.load(
      adUnitId: targetUnitId,
      request: const AdRequest(),
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: (ad) {
          _rewardedAd = ad;
          _isRewardedLoading = false;
          _rewardedRetryCount = 0;
        },
        onAdFailedToLoad: (error) {
          _rewardedAd = null;
          _isRewardedLoading = false;
          debugPrint('Rewarded ad failed with code ${error.code} ($targetUnitId)');
          if (_rewardedRetryCount < 3 && _isInitialized) {
            _rewardedRetryCount++;
            _rewardedRetryTimer = Timer(Duration(seconds: 3 * _rewardedRetryCount), preloadRewarded);
          }
        },
      ),
    );
  }

  /// Shows a rewarded ad. If an ad is currently loading, waits up to 4.5 seconds for it to finish.
  /// Invokes [onUserEarnedReward] if user watched the ad.
  Future<void> showRewardedAd({
    required Function(RewardItem reward) onUserEarnedReward,
    Function()? onAdDismissed,
    Function()? onAdFailedToLoad,
  }) async {
    // If not immediately available, give in-flight preload up to 4.5 seconds to finish
    if (_rewardedAd == null) {
      if (!_isRewardedLoading) {
        preloadRewarded();
      }
      final stopwatch = Stopwatch()..start();
      while (_rewardedAd == null && _isRewardedLoading && stopwatch.elapsedMilliseconds < 4500) {
        await Future.delayed(const Duration(milliseconds: 200));
      }
    }

    if (_rewardedAd != null) {
      _rewardedAd!.fullScreenContentCallback = FullScreenContentCallback(
        onAdShowedFullScreenContent: (ad) {
          SoundManager.instance.setAdShowing(true);
        },
        onAdDismissedFullScreenContent: (ad) {
          SoundManager.instance.setAdShowing(false);
          ad.dispose();
          _rewardedAd = null;
          preloadRewarded();
          onAdDismissed?.call();
        },
        onAdFailedToShowFullScreenContent: (ad, error) {
          SoundManager.instance.setAdShowing(false);
          ad.dispose();
          _rewardedAd = null;
          preloadRewarded();
          onAdFailedToLoad?.call();
        },
      );

      _rewardedAd!.show(
        onUserEarnedReward: (adWithoutView, reward) {
          onUserEarnedReward(reward);
        },
      );
    } else {
      preloadRewarded();
      onAdFailedToLoad?.call();
    }
  }
}
