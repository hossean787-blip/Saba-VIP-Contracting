import 'dart:convert';
import 'dart:io';

/// Optional AI assistant client.
///
/// Configure it at build time:
///   flutter build apk --dart-define=SOORA_AI_ENDPOINT=https://... \
///     --dart-define=SOORA_AI_KEY=...
///
/// No key is bundled with the application and the assistant is disabled until
/// an endpoint and key are supplied by the owner.
class AiClient {
  const AiClient({
    this.endpoint = const String.fromEnvironment('SOORA_AI_ENDPOINT'),
    this.apiKey = const String.fromEnvironment('SOORA_AI_KEY'),
    this.model = const String.fromEnvironment('SOORA_AI_MODEL',
        defaultValue: 'gpt-4o-mini'),
  });

  final String endpoint;
  final String apiKey;
  final String model;

  bool get isConfigured => endpoint.isNotEmpty && apiKey.isNotEmpty;

  Future<String> ask(String prompt) async {
    if (!isConfigured) {
      throw StateError('دستیار هوش مصنوعی پیکربندی نشده است.');
    }
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(endpoint));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $apiKey');
      request.write(jsonEncode(<String, dynamic>{
        'model': model,
        'messages': [
          {'role': 'user', 'content': prompt},
        ],
      }));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw HttpException('AI request failed: ${response.statusCode}');
      }
      final json = jsonDecode(body) as Map<String, dynamic>;
      final choices = json['choices'] as List<dynamic>?;
      if (choices == null || choices.isEmpty) return '';
      final message = (choices.first as Map<String, dynamic>)['message'];
      if (message is Map<String, dynamic>) {
        return message['content'] as String? ?? '';
      }
      return '';
    } finally {
      client.close(force: true);
    }
  }
}
