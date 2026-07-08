import 'dart:convert';
import 'package:demopresentation/models/ai_risk_model.dart';
import 'package:dio/dio.dart';

/// Thrown when a provider's response indicates a *daily* request quota has
/// been exhausted, as opposed to a short-term per-minute/per-token
/// throttle. Retrying a daily cap within the same run is pointless — it
/// won't reset for hours — so callers should stop dispatching further
/// batches to that provider entirely rather than burning time on retries
/// that are guaranteed to fail.
class AIQuotaExceededException implements Exception {
  final String provider;
  final String message;
  AIQuotaExceededException(this.provider, this.message);
  @override
  String toString() => message;
}

class AIService {
  // SECURITY: don't hardcode keys in source that ships inside the app
  // binary — anyone can unzip the APK/IPA and pull them straight out of the
  // Dart snapshot / strings. Pass them in at build/run time instead:
  //   flutter run --dart-define=GROQ_API_KEY=xxxxx --dart-define=GEMINI_API_KEY=yyyyy
  // and ideally proxy these calls through your own backend so keys never
  // reach the client at all. Get a free Groq key (no card) at
  // console.groq.com.
  static const String groqApiKey = String.fromEnvironment(
    "GROQ_API_KEY",
    defaultValue: "",
  );

  // Used only as a fallback if Groq's daily quota runs dry mid-run. Leave
  // blank to disable the fallback entirely — Groq errors will just surface
  // directly.
  static const String geminiApiKey = String.fromEnvironment(
    "GEMINI_API_KEY",
    defaultValue: "",
  );

  // Primary model. Fast (LPU hardware, typically sub-second), strong JSON
  // adherence, and Groq's free tier (1,000 req/day, 30 RPM as of mid-2026)
  // comfortably outpaces Gemini Flash's 20/day free cap for this workload.
  static const String groqModel = "llama-3.3-70b-versatile";
  static const String geminiModel = "gemini-2.5-flash-lite";

  final Dio dio = Dio();

  // Public entry point. Tries Groq first; if Groq's DAILY quota is
  // confirmed exhausted (not just a short throttle, which is retried
  // automatically) and a Gemini key is configured, transparently falls
  // back to Gemini so batch processing keeps going instead of stalling.
  Future<AIResponseModel> analyzeProject(
    String workLogs, {
    int maxRetries = 3,
  }) async {
    if (groqApiKey.isEmpty) {
      throw Exception(
        "GROQ_API_KEY not configured. Run with "
        "--dart-define=GROQ_API_KEY=your_key (get one free, no card, at "
        "console.groq.com).",
      );
    }

    try {
      return await _analyzeWithGroq(workLogs, maxRetries: maxRetries);
    } on AIQuotaExceededException {
      if (geminiApiKey.isEmpty) {
        rethrow; // no fallback configured
      }
      print("Groq daily quota exhausted — falling back to Gemini...");
      try {
        return await _callGemini(workLogs);
      } catch (geminiError) {
        print("Gemini fallback also failed: $geminiError");
        rethrow; // surface the original, more informative Groq error
      }
    }
  }

  Future<AIResponseModel> _analyzeWithGroq(
    String workLogs, {
    required int maxRetries,
  }) async {
    int attempt = 0;

    while (true) {
      try {
        return await _callGroq(workLogs);
      } on DioException catch (e) {
        final status = e.response?.statusCode;

        if (status != 429 && status != 503) {
          rethrow;
        }

        final message = (e.response?.data is Map)
            ? (e.response?.data["error"]?["message"]?.toString() ?? "")
            : "";
        final lowerMessage = message.toLowerCase();

        // Groq embeds the limit type in the message text rather than a
        // structured field — "requests per day (RPD)" / "tokens per day
        // (TPD)" means waiting won't help until the next UTC day.
        final isDailyQuota =
            lowerMessage.contains("per day") || lowerMessage.contains("(rpd)") || lowerMessage.contains("(tpd)");

        if (isDailyQuota) {
          throw AIQuotaExceededException(
            "Groq",
            "Groq daily request/token quota exhausted. Resets at midnight "
            "UTC, or check plans at https://console.groq.com/settings/billing",
          );
        }

        if (attempt >= maxRetries) {
          rethrow;
        }

        attempt++;

        // Prefer Groq's own signals over a guessed backoff: the
        // `retry-after` header if present, else a "try again in Ns"
        // pattern Groq sometimes embeds in the error message.
        final retryAfterHeader = e.response?.headers.value('retry-after');
        int? waitSeconds = retryAfterHeader != null
            ? int.tryParse(retryAfterHeader)
            : null;
        waitSeconds ??= _extractSecondsFromMessage(message);
        waitSeconds ??= 1 << (attempt - 1);

        print(
          "Groq throttled (status $status), retrying in "
          "${waitSeconds}s (attempt $attempt/$maxRetries)",
        );
        await Future.delayed(Duration(seconds: waitSeconds));
      }
    }
  }

  int? _extractSecondsFromMessage(String message) {
    final match = RegExp(r'try again in ([\d.]+)s').firstMatch(message.toLowerCase());
    if (match == null) return null;
    final seconds = double.tryParse(match.group(1) ?? '');
    return seconds?.ceil();
  }

  // Shared analysis prompt, used for every provider so results are scored
  // and summarized consistently regardless of which one actually answers.
  String _buildPrompt(String workLogs) {
    return """
You are a Senior IT Delivery Manager.

Analyze the following Redmine work logs.

Evaluate:

• Project Health
• Resource Utilization
• Delivery Risks
• Client Dependency
• Pending Approvals
• Blockers
• UAT Issues
• Bug Fixes
• Comment Quality
• Productivity

Return ONLY VALID JSON.

DO NOT return markdown.

DO NOT return explanation.

DO NOT return ```json.

Return EXACTLY this format:

{
  "healthScore":90,
  "riskCount":3,
  "riskLevel":"Medium",

  "summary":"Write an executive summary in 5-6 lines.",

  "topRisks":[
    "Risk 1",
    "Risk 2",
    "Risk 3"
  ],

  "recommendations":[
    "Recommendation 1",
    "Recommendation 2",
    "Recommendation 3"
  ]
}

Redmine Work Logs:

$workLogs
""";
  }

  // Strips ``` fences some models add even when JSON mode is requested,
  // instead of letting jsonDecode throw on a batch.
  String _stripFences(String text) {
    text = text.trim();
    if (text.startsWith("```")) {
      text = text
          .replaceFirst(RegExp(r'^```json'), '')
          .replaceFirst(RegExp(r'^```'), '')
          .replaceFirst(RegExp(r'```$'), '')
          .trim();
    }
    return text;
  }

  // Primary provider: Groq's OpenAI-compatible chat completions endpoint.
  Future<AIResponseModel> _callGroq(String workLogs) async {
    const url = "https://api.groq.com/openai/v1/chat/completions";

    try {
      final response = await dio.post(
        url,
        options: Options(
          headers: {
            "Content-Type": "application/json",
            "Authorization": "Bearer $groqApiKey",
          },
        ),
        data: {
          "model": groqModel,
          "temperature": 0.2,
          // Groq's TPM quota is charged on prompt_tokens + max_tokens
          // *reserved upfront*, not on what's actually written. This JSON
          // schema (short summary + a few bullets) never needs anywhere
          // near 2048 — 800 leaves comfortable headroom while roughly
          // halving what each call reserves against the 12,000 TPM
          // free-tier ceiling.
          "max_tokens": 800,
          "response_format": {"type": "json_object"},
          "messages": [
            {"role": "user", "content": _buildPrompt(workLogs)},
          ],
        },
      );

      final choice = response.data["choices"][0];
      final finishReason = choice["finish_reason"];

      if (finishReason == "length") {
        print(
          "WARNING: Groq response was truncated (finish_reason: length). "
          "Consider raising max_tokens or shrinking batchSize.",
        );
      }

      String text = choice["message"]["content"];

      print("========== GROQ RESPONSE ==========");
      print(text);
      print("====================================");

      final Map<String, dynamic> json = jsonDecode(_stripFences(text));

      return AIResponseModel.fromJson(json);
    } on DioException catch (e) {
      print("GROQ STATUS : ${e.response?.statusCode}");
      print("GROQ DATA : ${e.response?.data}");
      rethrow;
    } catch (e) {
      print("Groq Parsing Error : $e");
      rethrow;
    }
  }

  // Fallback provider: Gemini 2.5 Flash-Lite, only used if Groq's daily
  // quota is exhausted and GEMINI_API_KEY is configured.
  Future<AIResponseModel> _callGemini(String workLogs) async {
    final url =
        "https://generativelanguage.googleapis.com/v1beta/models/$geminiModel:generateContent?key=$geminiApiKey";

    try {
      final response = await dio.post(
        url,
        options: Options(headers: {"Content-Type": "application/json"}),
        data: {
          "contents": [
            {
              "parts": [
                {"text": _buildPrompt(workLogs)},
              ],
            },
          ],
          "generationConfig": {
            "temperature": 0.2,
            "maxOutputTokens": 4096,
            // Thinking tokens are deducted from this same budget and will
            // truncate the JSON if left on — see the MAX_TOKENS issue this
            // caused previously.
            "thinkingConfig": {"thinkingBudget": 0},
            "responseMimeType": "application/json",
          },
        },
      );

      final candidate = response.data["candidates"][0];
      final finishReason = candidate["finishReason"];

      if (finishReason == "MAX_TOKENS") {
        print(
          "WARNING: Gemini fallback response was truncated (MAX_TOKENS).",
        );
      }

      String text = candidate["content"]["parts"][0]["text"];

      print("========== GEMINI RESPONSE (fallback) ==========");
      print(text);
      print("==================================================");

      final Map<String, dynamic> json = jsonDecode(_stripFences(text));

      return AIResponseModel.fromJson(json);
    } on DioException catch (e) {
      print("GEMINI STATUS : ${e.response?.statusCode}");
      print("GEMINI DATA : ${e.response?.data}");
      rethrow;
    } catch (e) {
      print("Gemini Parsing Error : $e");
      rethrow;
    }
  }
}