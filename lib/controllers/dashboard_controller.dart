import 'dart:convert';
import 'dart:typed_data';

import 'package:csv/csv.dart';
// Handles .xlsx / .xls parsing. Not in this project's pubspec yet — add
// it (e.g. `excel: ^4.0.0`, check pub.dev for the current version since
// this environment can't fetch that page to confirm for you) and run
// `flutter pub get` before this compiles.
import 'package:excel/excel.dart' as xlsx;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/ai_risk_model.dart';
import '../models/redmine_entry.dart';
import '../services/ai_service.dart';
import '../utils/snackbar_helper.dart';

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

  // How many Redmine rows go into a single AI call. Groq's free tier TPM
  // (tokens-per-minute) budget is charged on prompt_tokens + max_tokens
  // *reserved upfront* per request (see ai_service.dart), so this directly
  // controls how much of that 12,000 TPM ceiling each call eats. At ~44
  // tokens/row (measured empirically) + the 800-token reservation, 50 rows
  // lands around 3,000 tokens/request — about 4 requests/minute sustainable
  // against the free tier, matching the pacing below.
  static const int batchSize = 50;

  // Groq is fast enough (often sub-second) that running several requests
  // concurrently was actually the problem, not the fix: multiple in-flight
  // requests each reserve tokens against the SAME rolling 12,000 TPM
  // window, so running several at once blows through it almost
  // immediately. Sequential (1) avoids that pile-up entirely.
  static const int maxConcurrentRequests = 1;

  // Explicit pacing between calls. Groq responding in ~1s doesn't mean
  // it's safe to fire the next request in 1s — the TPM window is a rolling
  // 60s budget, so calls need to be spaced out even when sequential and
  // fast. ~15s between calls keeps sustained throughput under the 12,000
  // TPM ceiling with some margin (4/min × ~3,000 tokens ≈ 12,000).
  static const Duration interBatchDelay = Duration(seconds: 15);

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

  // Clears every piece of displayed state back to its default, so a new
  // upload starts from a genuinely blank dashboard instead of showing
  // leftover results from whatever report was analyzed before it.
  void _resetDashboardState() {
    totalHours.value = 0.0;
    totalProjects.value = 0;
    totalUsers.value = 0;
    riskCount.value = 0;
    healthScore.value = 0.0;
    commentQuality.value = 0.0;
    aiSummary.value = "";
    currentBatch.value = 0;
    totalBatches.value = 0;
    quotaExhausted.value = false;
    projectHours.clear();
    userHours.clear();
    activityCount.clear();
    riskComments.clear();
    recommendations.clear();
    riskLevel = "Low";
  }

  // Renamed from uploadCSV — it now accepts .csv, .xlsx, and .xls, so the
  // old name was misleading. If dashboard_screen.dart still calls
  // controller.uploadCSV, update that call site to uploadReport.
  Future<void> uploadReport() async {
    try {
      isLoading.value = true;
      update();

      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ["csv", "xlsx", "xls"],
      );

      if (result == null) {
        isLoading.value = false;
        update();
        return;
      }

      final bytes = result.files.single.bytes!;
      final fileName = result.files.single.name.toLowerCase();

      final List<List<dynamic>> rows;
      if (fileName.endsWith(".xlsx") || fileName.endsWith(".xls")) {
        rows = _parseExcel(bytes);
      } else {
        rows = _parseCsv(bytes);
      }

      entries.clear();

      // Was only clearing `entries` here — everything else (risks,
      // recommendations, hours breakdowns, health score, AI summary) stayed
      // on screen from the PREVIOUS report for the entire duration of the
      // new file's processing, since those don't get overwritten until
      // calculateData() finishes its whole pipeline (including AI batch
      // analysis, which can take a while). That meant the dashboard showed
      // a stale mix of old risks/charts next to new totals until the very
      // end. Resetting everything up front and updating immediately makes
      // the old report disappear the moment a new upload starts, instead
      // of lingering until the new one is fully processed.
      _resetDashboardState();
      update();

      for (int i = 1; i < rows.length; i++) {
        // Pad short rows instead of skipping them outright — Excel in
        // particular often drops trailing empty cells from a row entirely
        // rather than keeping them as blanks, which would otherwise cause
        // real rows to be silently dropped just for having an empty last
        // column.
        final row = _padRow(rows[i], 14);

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
        showAppSnackbar(
          title: "Success",
          message: "Report uploaded successfully",
        );
      });
    } catch (e) {
      print("Upload Error : $e");
      Future.delayed(const Duration(milliseconds: 300), () {
        showAppSnackbar(
          title: "Error",
          message: "Failed to process file: $e",
          isError: true,
        );
      });
    } finally {
      isLoading.value = false;
      update();
    }
  }

  List<List<dynamic>> _parseCsv(Uint8List bytes) {
    String csvString;
    try {
      csvString = utf8.decode(bytes);
    } on FormatException {
      // Redmine/Excel exports saved on Windows are very often
      // Windows-1252, not UTF-8 — any accented name, curly quote, or
      // special character in a comment breaks a strict UTF-8 decode
      // ("Missing extension byte"). Latin-1 never throws and covers the
      // large majority of Windows-1252 characters correctly, so it's a
      // safe fallback rather than crashing the whole upload.
      print("CSV is not valid UTF-8 — falling back to Latin-1 decoding");
      csvString = latin1.decode(bytes);
    }

    // Strip a UTF-8 byte-order-mark if present (common in Excel's
    // "CSV UTF-8" export option) so it doesn't get baked into the first
    // column's header/value.
    if (csvString.isNotEmpty && csvString.codeUnitAt(0) == 0xFEFF) {
      csvString = csvString.substring(1);
    }

    return const CsvToListConverter(
      shouldParseNumbers: false,
      eol: "\n",
    ).convert(csvString);
  }

  List<List<dynamic>> _parseExcel(Uint8List bytes) {
    final workbook = xlsx.Excel.decodeBytes(bytes);

    if (workbook.tables.isEmpty) {
      throw Exception("Excel file has no sheets.");
    }

    // Use the first sheet — most Redmine/manual exports only have one, and
    // picking the first avoids needing the user to name a specific tab.
    final sheetName = workbook.tables.keys.first;
    final sheet = workbook.tables[sheetName]!;

    return sheet.rows.map((row) {
      return row.map((cell) {
        if (cell == null || cell.value == null) return "";
        return cell.value.toString();
      }).toList();
    }).toList();
  }

  List<dynamic> _padRow(List<dynamic> row, int minLength) {
    if (row.length >= minLength) return row;
    return [...row, ...List.filled(minLength - row.length, "")];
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

        // Pace requests so sustained throughput stays under Groq's rolling
        // TPM window — see interBatchDelay comment above. Skip the wait if
        // this was the last batch or the quota already died, since there's
        // nothing left to protect.
        if (!quotaExhausted && nextIndex < batches.length) {
          await Future.delayed(interBatchDelay);
        }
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
