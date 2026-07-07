import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/ai_risk_model.dart';
import '../models/redmine_entry.dart';
import '../services/ai_service.dart';

class DashboardController extends GetxController {
  final AIService aiService = AIService();

  RxList<RedmineEntry> entries = <RedmineEntry>[].obs;

  RxDouble totalHours = 0.0.obs;
  RxInt totalProjects = 0.obs;
  RxInt totalUsers = 0.obs;

  RxInt riskCount = 0.obs;

  RxDouble healthScore = 0.0.obs;

  RxDouble commentQuality = 0.0.obs;

  RxString aiSummary = "".obs;

  RxBool isLoading = false.obs;

  // Batch-processing progress, so the UI can show "Analyzing batch 2 of 5"
  // instead of a single indeterminate spinner while the whole sheet scans.
  RxInt currentBatch = 0.obs;
  RxInt totalBatches = 0.obs;
  RxBool quotaExhausted = false.obs;

  // How many Redmine rows go into a single AI call. The JSON *output*
  // (summary + a handful of risks/recommendations) is roughly fixed length
  // regardless of how many rows go in, so this can be much larger than it
  // sounds. NOTE: Groq's free tier has a much smaller tokens-per-minute
  // ceiling than Gemini's did (thousands, not hundreds of thousands), so
  // unlike with Gemini, pushing this too high per batch eats into that TPM
  // budget fast and causes more 429 throttling, not less. If you see
  // "Groq throttled" in the console often, lower this rather than raising
  // maxConcurrentRequests.
  static const int batchSize = 80;

  // How many batches run at the same time. Sequential batches means total
  // time = (batches × latency-per-call) — running several in parallel
  // divides that roughly by this number. Kept lower than before because
  // concurrent requests to Groq's free tier share the same per-minute
  // token budget across all of them; too much concurrency just trades
  // "slow" for "lots of 429s" (which analyzeProject retries, but retries
  // still cost time). Groq is fast enough per-call that even modest
  // concurrency is a big win over sequential.
  static const int maxConcurrentRequests = 3;

  Map<String, double> projectHours = {};

  // Used by the "Project Hours" bars on screen. Was previously a hardcoded
  // `/ 100`, which breaks (bars overflow / assertion errors in debug mode)
  // as soon as any project logs more than 100 hours.
  double get maxProjectHours => projectHours.values.isEmpty
      ? 1
      : projectHours.values.reduce((a, b) => a > b ? a : b);

  Map<String, double> userHours = {};

  Map<String, int> activityCount = {};

  List<String> riskComments = [];

  List<String> recommendations = [];

  String riskLevel = "Low";

  RxString lastUpdated = "--".obs;

  Future<void> uploadCSV() async {
    try {
      isLoading.value = true;
      update();

      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ["csv"],
      );

      if (result == null) {
        isLoading.value = false;
        update();
        return;
      }

      final bytes = result.files.single.bytes!;

      final csvString = utf8.decode(bytes);

      final rows = const CsvToListConverter(
        shouldParseNumbers: false,
        eol: "\n",
      ).convert(csvString);

      entries.clear();

      for (int i = 1; i < rows.length; i++) {
        final row = rows[i];

        if (row.length < 14) continue;

        entries.add(
          RedmineEntry(
            project: row[0].toString(),
            user: row[5].toString(),
            activity: row[6].toString(),
            comment: row[12].toString(),
            hours: double.tryParse(row[13].toString()) ?? 0,
          ),
        );
      }

      await calculateData();

      Future.delayed(const Duration(milliseconds: 300), () {
        Get.showSnackbar(
          const GetSnackBar(
            title: "Success",
            message: "Report uploaded successfully",
            duration: Duration(seconds: 3),
          ),
        );
      });
    } catch (e) {
      // Was: title "Success" / message "Error" — a copy-paste bug that
      // always showed a "Success" snackbar even on failure, with no detail
      // on what actually went wrong. Now shows a real error title + the
      // exception message so you can tell what happened (bad file, bad
      // column count, etc).
      print("CSV Upload Error : $e");
      Future.delayed(const Duration(milliseconds: 300), () {
        Get.showSnackbar(
          GetSnackBar(
            title: "Error",
            message: "Failed to process file: $e",
            duration: const Duration(seconds: 4),
            backgroundColor: Colors.red.shade700,
          ),
        );
      });
    } finally {
      isLoading.value = false;
      update();
    }
  }

  Future<void> calculateData() async {
    // ==========================================
    // Basic KPIs
    // ==========================================

    totalHours.value = entries.fold(0.0, (sum, item) => sum + item.hours);

    totalProjects.value = entries.map((e) => e.project).toSet().length;

    totalUsers.value = entries.map((e) => e.user).toSet().length;

    // ==========================================
    // Prepare Work Logs for Gemini
    // ==========================================

    if (entries.isEmpty) {
      aiSummary.value = "No work logs found.";

      update();

      return;
    }

    // ==========================================
    // Split the FULL entry list into batches instead of only analyzing
    // the first 100 rows. Each batch is sent to Gemini separately and the
    // per-batch results are merged afterwards. This is what makes the
    // dashboard reflect the whole uploaded sheet, not just a slice of it.
    // ==========================================

    final List<List<RedmineEntry>> batches = [];
    for (int i = 0; i < entries.length; i += batchSize) {
      batches.add(
        entries.sublist(
          i,
          (i + batchSize > entries.length) ? entries.length : i + batchSize,
        ),
      );
    }

    totalBatches.value = batches.length;
    currentBatch.value = 0;

    final batchResults = await _analyzeBatchesConcurrently(batches);

    currentBatch.value = 0;
    totalBatches.value = 0;

    final merged = AIResponseModel.merge(batchResults);

    if (merged.riskLevel == "Unknown" && merged.summary.isEmpty) {
      // Every single batch failed (e.g. no internet / bad key) — fall back
      // to statistics-only mode, same as before.
      healthScore.value = 0;
      riskCount.value = 0;
      riskLevel = "Unknown";
      aiSummary.value = quotaExhausted.value
          ? """
The AI provider's daily request quota was exhausted before any batch could complete.

Dashboard statistics below are still calculated from 100% of the uploaded rows —
only the AI risk/recommendation analysis was skipped.

Groq's quota resets at midnight UTC. If you've configured GEMINI_API_KEY as a
fallback, check the logs — it may have hit its own limit too.
"""
          : """
Unable to analyze the report using AI.

Dashboard statistics are calculated successfully.

Please verify:
• Internet Connection
• GROQ_API_KEY is set (and GEMINI_API_KEY if using it as a fallback)
• AI provider response
""";
      riskComments.clear();
      recommendations.clear();
    } else {
      healthScore.value = merged.healthScore;
      riskCount.value = merged.riskCount;
      riskLevel = merged.riskLevel;
      aiSummary.value = quotaExhausted.value
          ? "⚠️ The AI provider's daily quota ran out partway through — the "
              "summary below only covers the batches analyzed before that "
              "happened. All KPI numbers still reflect the full sheet.\n\n"
              "${merged.summary}"
          : merged.summary;
      riskComments = merged.topRisks;
      recommendations = merged.recommendations;
    }

    // ==========================================
    // Project Hours
    // ==========================================

    projectHours.clear();

    for (var entry in entries) {
      projectHours[entry.project] =
          (projectHours[entry.project] ?? 0) + entry.hours;
    }

    // ==========================================
    // Team Utilization
    // ==========================================

    userHours.clear();

    for (var entry in entries) {
      userHours[entry.user] = (userHours[entry.user] ?? 0) + entry.hours;
    }

    // ==========================================
    // Activity Distribution
    // ==========================================

    activityCount.clear();

    for (var entry in entries) {
      activityCount[entry.activity] = (activityCount[entry.activity] ?? 0) + 1;
    }

    // ==========================================
    // Comment Quality Score
    // ==========================================

    int goodComments = 0;

    for (var entry in entries) {
      final comment = entry.comment.trim();

      if (comment.length > 20) {
        goodComments++;
      }
    }

    commentQuality.value = entries.isEmpty
        ? 0
        : (goodComments / entries.length) * 100;

    // ==========================================
    // Improve Health Score
    // ==========================================

    // If AI didn't return health score,
    // calculate a fallback score.

    if (healthScore.value == 0 && entries.isNotEmpty) {
      final riskScore = 100 - ((riskCount.value / entries.length) * 100);

      healthScore.value = ((riskScore * 0.6) + (commentQuality.value * 0.4));

      if (healthScore.value > 100) {
        healthScore.value = 100;
      }
    }

    // ==========================================
    // Append AI Insights
    // ==========================================

    String risks = "";

    for (var risk in riskComments) {
      risks += "• $risk\n";
    }

    String recommendationText = "";

    for (var rec in recommendations) {
      recommendationText += "• $rec\n";
    }

    // If AI failed

    if (risks.isEmpty) {
      risks = "• No significant risks detected.";
    }

    if (recommendationText.isEmpty) {
      recommendationText = "• Continue monitoring project progress.";
    }

    // ==========================================
    // Merge Dashboard Summary
    // ==========================================

    aiSummary.value =
        """

📊 Executive Summary

${aiSummary.value}

-----------------------------------------

Projects
${totalProjects.value}

Resources
${totalUsers.value}

Hours Logged
${totalHours.value.toStringAsFixed(1)}

Tasks
${entries.length}

Project Health
${healthScore.value.toStringAsFixed(0)}%

Risk Level
$riskLevel

Comment Quality
${commentQuality.value.toStringAsFixed(0)}%

-----------------------------------------

Top Risks

$risks

-----------------------------------------

Recommendations

$recommendationText

""";

    // ==========================================
    // Dashboard Logs
    // ==========================================

    print("===============");
    print("Projects : ${totalProjects.value}");
    print("Users : ${totalUsers.value}");
    print("Hours : ${totalHours.value}");
    print("Risk : ${riskCount.value}");
    print("Health : ${healthScore.value}");
    print("Quality : ${commentQuality.value}");
    print("===============");
    update();
  }

  // ==========================================
  // Runs Gemini calls for all batches with a capped number running at once
  // (maxConcurrentRequests), instead of strictly one after another. Dart is
  // single-threaded, so incrementing `nextIndex` before the first `await`
  // in each worker iteration is safe — there's no race condition here even
  // though several workers share it.
  // ==========================================
  Future<List<AIResponseModel>> _analyzeBatchesConcurrently(
    List<List<RedmineEntry>> batches,
  ) async {
    final results = List<AIResponseModel?>.filled(batches.length, null);
    int nextIndex = 0;
    int completedCount = 0;
    bool quotaExhausted = false;

    Future<void> worker() async {
      while (true) {
        // Stop entirely once the daily quota is confirmed dead — every
        // remaining call would fail the exact same way, so there's no
        // point burning more time (or more of tomorrow's quota headroom)
        // on guaranteed failures.
        if (nextIndex >= batches.length || quotaExhausted) return;
        final i = nextIndex;
        nextIndex++;

        final workLogs = batches[i]
            .map((e) {
              return """
Project : ${e.project}
User : ${e.user}
Activity : ${e.activity}
Hours : ${e.hours}

Comment :
${e.comment}
""";
            })
            .join("\n\n");

        try {
          results[i] = await aiService.analyzeProject(workLogs);
        } on AIQuotaExceededException catch (e) {
          print("AI quota exhausted on batch ${i + 1}: $e");
          quotaExhausted = true;
          results[i] = AIResponseModel.empty();
        } catch (e) {
          // One failed batch shouldn't kill the whole report — record an
          // empty placeholder and keep going so other batches still
          // contribute to the merged dashboard result.
          print("AI Error on batch ${i + 1} : $e");
          results[i] = AIResponseModel.empty();
        }

        completedCount++;
        currentBatch.value = completedCount;
        aiSummary.value = quotaExhausted
            ? "⚠️ AI provider quota reached after $completedCount of "
                "${batches.length} batches — finishing up with what was "
                "analyzed so far..."
            : "🤖 AI is analyzing your report... "
                "($completedCount of ${batches.length} batches done)";
        update();
      }
    }

    // Don't spin up more workers than there are batches to process.
    final workerCount = maxConcurrentRequests < batches.length
        ? maxConcurrentRequests
        : batches.length;

    await Future.wait(List.generate(workerCount, (_) => worker()));

    this.quotaExhausted.value = quotaExhausted;

    return results.cast<AIResponseModel>();
  }
}