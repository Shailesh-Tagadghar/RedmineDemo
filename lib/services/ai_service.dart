import 'dart:convert';
import 'package:dio/dio.dart';

class AIService {
  static const apiKey = "";

  final Dio dio = Dio();

  Future<String> analyzeComment(String comment) async {
    final url =
        "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=$apiKey";

    final response = await dio.post(
      url,
      data: {
        "contents": [
          {
            "parts": [
              {
                "text":
                    """
You are a Delivery Risk Analyzer.

Analyze this Redmine work log.

Return ONLY JSON.

{
"risk":true,
"severity":"Low",
"category":"Development",
"reason":"..."
}

Work Log:

$comment
""",
              },
            ],
          },
        ],
      },
    );

    return response.data["candidates"][0]["content"]["parts"][0]["text"];
  }
}
