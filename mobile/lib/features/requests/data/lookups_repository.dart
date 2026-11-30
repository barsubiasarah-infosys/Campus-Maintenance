import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../domain/request_models.dart';

/// Repository contract for active facility and category lookup endpoints
/// (`GET /api/v1/categories/`, `GET /api/v1/buildings/`, `GET /api/v1/rooms/?building=`).
abstract interface class LookupsRepository {
  Future<List<Category>> listCategories();

  Future<List<Building>> listBuildings();

  Future<List<Room>> listRooms({required int buildingId});
}

/// Production [LookupsRepository] backed by M2's [ApiClient].
class ApiLookupsRepository implements LookupsRepository {
  const ApiLookupsRepository({required this.apiClient});

  final ApiClient apiClient;

  @override
  Future<List<Category>> listCategories() async {
    final response = await apiClient.get<Object?>('categories/');
    return parseLookupList(response.data, Category.fromJson);
  }

  @override
  Future<List<Building>> listBuildings() async {
    final response = await apiClient.get<Object?>('buildings/');
    return parseLookupList(response.data, Building.fromJson);
  }

  @override
  Future<List<Room>> listRooms({required int buildingId}) async {
    final response = await apiClient.get<Object?>(
      'rooms/',
      queryParameters: <String, dynamic>{'building': buildingId},
    );
    return parseLookupList(response.data, Room.fromJson);
  }

  /// Parses an unpaginated JSON array (or tolerantly unwraps a `{results: [...]}`
  /// envelope) into a typed list.
  static List<T> parseLookupList<T>(
    Object? rawData,
    T Function(Object? item) itemFromJson,
  ) {
    final Object? rawItems;
    if (rawData is List) {
      rawItems = rawData;
    } else if (rawData is Map && rawData['results'] is List) {
      rawItems = rawData['results'];
    } else {
      throw invalidRequestPayloadException();
    }

    final list = rawItems as List;
    return List<T>.unmodifiable(<T>[
      for (final item in list) itemFromJson(item),
    ]);
  }
}

final lookupsRepositoryProvider = Provider<LookupsRepository>((ref) {
  return ApiLookupsRepository(apiClient: ref.watch(apiClientProvider));
});
