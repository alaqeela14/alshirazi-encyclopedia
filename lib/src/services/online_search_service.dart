import 'dart:convert';
import 'package:http/http.dart' as http;
import 'search_index_service.dart';

class OnlineSearchService {
  static const String _baseUrl = String.fromEnvironment('FIQH_SEARCH_API_URL');

  static Future<List<SearchHit>> search({
    required String query,
    bool phrase = false,
    List<int>? volumeNumbers,
    int limit = 100,
  }) async {
    if (_baseUrl.isEmpty) {
      throw StateError('لم يتم نشر خادم البحث بعد أو لم يُربط عنوانه بنسخة التطبيق.');
    }
    final baseUrl = _baseUrl.replaceFirst(RegExp(r'/+, "");
    final params = <String, String>{
      'q': query,
      'type': phrase ? 'phrase' : 'words',
      'limit': '$limit',
    };
    if (volumeNumbers != null && volumeNumbers.isNotEmpty) {
      params['volumes'] = volumeNumbers.join(',');
    }
    final uri = Uri.parse('$baseUrl/api/search').replace(queryParameters: params);
    final response = await http.get(uri).timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw Exception('خادم البحث أعاد رمز ${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final items = decoded['items'] as List<dynamic>? ?? const [];
    return items.map((item) {
      final row = item as Map<String, dynamic>;
      return SearchHit(
        bookId: (row['bookId'] as num).toInt(),
        title: row['title'] as String,
        epubFile: row['epubFile'] as String,
        pageNumber: (row['pageNumber'] as num).toInt(),
        excerpt: row['excerpt'] as String? ?? '',
        matchedTerms: (row['matchedTerms'] as List<dynamic>? ?? const []).cast<String>(),
      );
    }).toList(growable: false);
  }
}
), "");
    final params = <String, String>{
      'q': query,
      'type': phrase ? 'phrase' : 'words',
      'limit': '$limit',
    };
    if (volumeNumbers != null && volumeNumbers.isNotEmpty) {
      params['volumes'] = volumeNumbers.join(',');
    }
    final uri = Uri.parse('$baseUrl/api/search').replace(queryParameters: params);
    final response = await http.get(uri).timeout(const Duration(seconds: 45));
    if (response.statusCode != 200) {
      throw Exception('خادم البحث أعاد رمز ${response.statusCode}');
    }
    final decoded = jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
    final items = decoded['items'] as List<dynamic>? ?? const [];
    return items.map((item) {
      final row = item as Map<String, dynamic>;
      return SearchHit(
        bookId: (row['bookId'] as num).toInt(),
        title: row['title'] as String,
        epubFile: row['epubFile'] as String,
        pageNumber: (row['pageNumber'] as num).toInt(),
        excerpt: row['excerpt'] as String? ?? '',
        matchedTerms: (row['matchedTerms'] as List<dynamic>? ?? const []).cast<String>(),
      );
    }).toList(growable: false);
  }
}
