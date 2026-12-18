import 'package:facebook_app_events/facebook_app_events.dart';
import 'package:flutter/foundation.dart';

/// Centralized Service for Meta (Facebook) App Events & Pixel Tracking.
/// Supports both Mobile (Android/iOS via Facebook Mobile SDK) and Web (via Meta Pixel).
class MetaEventsService {
  static final FacebookAppEvents _facebookAppEvents = FacebookAppEvents();

  /// Initialize Meta SDK and enable advertiser tracking & auto event logging
  static Future<void> initialize() async {
    try {
      if (!kIsWeb) {
        debugPrint('[MetaEventsService] Initializing Meta Mobile SDK...');
        await _facebookAppEvents.setAutoLogAppEventsEnabled(true);
        debugPrint('[MetaEventsService] AutoLogAppEvents enabled');
        await _facebookAppEvents.setAdvertiserTracking(enabled: true);
        debugPrint('[MetaEventsService] AdvertiserTracking enabled');
        final anonId = await _facebookAppEvents.getAnonymousId();
        debugPrint(
          '[MetaEventsService] ✅ Mobile SDK Initialized properly! Anonymous ID: ',
        );
      } else {
        debugPrint('[MetaEventsService] Web Pixel Initialized');
      }
    } catch (e, stack) {
      debugPrint('[MetaEventsService] ❌ Error initializing Meta SDK: $e');
      debugPrint('[MetaEventsService] Stack: $stack');
    }
  }

  /// Track a generic event with optional parameters
  static Future<void> trackEvent(
    String eventName, {
    Map<String, dynamic>? parameters,
  }) async {
    try {
      if (!kIsWeb) {
        await _facebookAppEvents.logEvent(
          name: eventName,
          parameters: parameters,
        );
      }
      debugPrint(
        '[MetaEventsService] Tracked Event: $eventName, Params: $parameters',
      );
    } catch (e) {
      debugPrint('[MetaEventsService] Error tracking event $eventName: $e');
    }
  }

  /// Track PageView event
  static Future<void> trackPageView() async {
    await trackEvent('PageView');
  }

  /// Track ViewContent event (e.g. when watching a movie, show, or reel)
  static Future<void> trackViewContent({
    required String contentId,
    required String contentType,
    String? title,
    double? value,
    String currency = 'INR',
  }) async {
    final params = <String, dynamic>{
      'fb_content_id': contentId,
      'fb_content_type': contentType,
      'fb_currency': currency,
    };
    if (title != null) params['fb_content_title'] = title;
    if (value != null) params['fb_value'] = value;

    try {
      if (!kIsWeb) {
        await _facebookAppEvents.logViewContent(
          id: contentId,
          type: contentType,
          currency: currency,
          price: value ?? 0.0,
        );
      }
      debugPrint(
        '[MetaEventsService] Tracked ViewContent: $contentId ($contentType)',
      );
    } catch (e) {
      debugPrint('[MetaEventsService] Error tracking ViewContent: $e');
      await trackEvent('ViewContent', parameters: params);
    }
  }

  /// Track Search event
  static Future<void> trackSearch({required String query}) async {
    try {
      if (!kIsWeb) {
        await _facebookAppEvents.logEvent(
          name: 'fb_mobile_search',
          parameters: {'fb_search_string': query},
        );
      }
      debugPrint('[MetaEventsService] Tracked Search: $query');
    } catch (e) {
      debugPrint('[MetaEventsService] Error tracking Search: $e');
      await trackEvent('Search', parameters: {'query': query});
    }
  }

  /// Track Purchase event (e.g. subscription or content purchase)
  static Future<void> trackPurchase({
    required double amount,
    String currency = 'INR',
    Map<String, dynamic>? parameters,
  }) async {
    try {
      if (!kIsWeb) {
        await _facebookAppEvents.logPurchase(
          amount: amount,
          currency: currency,
          parameters: parameters,
        );
      }
      debugPrint('[MetaEventsService] Tracked Purchase: $amount $currency');
    } catch (e) {
      debugPrint('[MetaEventsService] Error tracking Purchase: $e');
      await trackEvent(
        'Purchase',
        parameters: {'value': amount, 'currency': currency, ...?parameters},
      );
    }
  }

  /// Track CompleteRegistration event (e.g. user signup/login completed)
  static Future<void> trackCompleteRegistration({
    String registrationMethod = 'OTP',
  }) async {
    try {
      if (!kIsWeb) {
        await _facebookAppEvents.logCompletedRegistration(
          registrationMethod: registrationMethod,
        );
      }
      debugPrint(
        '[MetaEventsService] Tracked CompleteRegistration via $registrationMethod',
      );
    } catch (e) {
      debugPrint('[MetaEventsService] Error tracking CompleteRegistration: $e');
      await trackEvent(
        'CompleteRegistration',
        parameters: {'registration_method': registrationMethod},
      );
    }
  }

  /// Track Subscribe event
  static Future<void> trackSubscribe({
    required double price,
    String currency = 'INR',
    String? planName,
  }) async {
    final params = <String, dynamic>{
      'value': price,
      'currency': currency,
      if (planName != null) 'plan_name': planName,
    };
    await trackEvent('Subscribe', parameters: params);
  }
}
