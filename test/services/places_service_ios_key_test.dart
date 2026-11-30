import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:seddo/core/utils/map_config.dart';
import 'package:seddo/services/places_service.dart';

class _CapturingPlacesAdapter implements HttpClientAdapter {
  String? autocompleteApiKeyHeader;
  String? geocodeApiKeyParam;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.uri.toString().contains('places:autocomplete')) {
      autocompleteApiKeyHeader = options.headers['X-Goog-Api-Key']?.toString();
      return ResponseBody.fromString(
        jsonEncode({
          'suggestions': [
            {
              'placePrediction': {
                'placeId': 'ChIJ_dakar_almadies',
                'text': {'text': 'Almadies, Dakar, Sénégal'},
                'structuredFormat': {
                  'mainText': {'text': 'Almadies'},
                  'secondaryText': {'text': 'Dakar, Sénégal'},
                },
              },
            },
          ],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }

    if (options.uri.toString().contains('geocode/json')) {
      geocodeApiKeyParam = options.queryParameters['key']?.toString();
    }

    return ResponseBody.fromString(
      jsonEncode({'results': []}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
  });

  group('iOS Maps Key & Dynamic PlacesService Tests', () {
    test(
      'On iOS, MapConfig.apiKey uses the REST key (android) instead of the iOS SDK-restricted key',
      () {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        MapConfig.updateKeys(
          android: 'REMOTE_ANDROID_REST_KEY',
          ios: 'REMOTE_IOS_SDK_KEY',
          web: 'REMOTE_WEB_KEY',
        );

        expect(MapConfig.hasRemoteKeys, isTrue);
        expect(MapConfig.googleMapsApiKeyIos, equals('REMOTE_IOS_SDK_KEY'));
        expect(MapConfig.apiKey, equals('REMOTE_ANDROID_REST_KEY'));
        expect(
          MapConfig.restApiKeyCandidates,
          equals([
            'REMOTE_ANDROID_REST_KEY',
            'REMOTE_WEB_KEY',
            'REMOTE_IOS_SDK_KEY',
          ]),
        );
      },
    );

    test(
      'PlacesService dynamically picks up keys updated from /v1/app/params after construction',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

        final adapter = _CapturingPlacesAdapter();
        final dio = Dio()..httpClientAdapter = adapter;

        // 1. Créer PlacesService AVANT la réception des clés de /v1/app/params
        final service = PlacesService(null, dio);

        // 2. Simuler la mise à jour asynchrone des clés depuis GET /v1/app/params
        MapConfig.updateKeys(
          android: 'FRESH_BACKEND_REST_KEY',
          ios: 'FRESH_BACKEND_IOS_KEY',
          web: 'FRESH_BACKEND_WEB_KEY',
        );

        // 3. PlacesService doit immédiatement utiliser la nouvelle clé REST
        expect(service.effectiveApiKey, equals('FRESH_BACKEND_REST_KEY'));

        final results = await service.autocomplete('Almadies');
        expect(results, isNotEmpty);
        expect(results.first.mainText, equals('Almadies'));
        expect(adapter.autocompleteApiKeyHeader, equals('FRESH_BACKEND_REST_KEY'));
        expect(adapter.geocodeApiKeyParam, equals('FRESH_BACKEND_REST_KEY'));
      },
    );
  });
}
