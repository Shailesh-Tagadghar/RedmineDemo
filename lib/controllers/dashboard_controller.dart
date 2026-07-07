import 'dart:convert';

import 'package:csv/csv.dart';
import 'package:demopresentation/services/ai_service.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../models/redmine_entry.dart';

class DashboardController extends GetxController {
  RxList<RedmineEntry> entries = <RedmineEntry>[].obs;

  RxDouble totalHours = 0.0.obs;

  RxInt totalProjects = 0.obs;

  RxInt totalUsers = 0.obs;

  RxInt riskCount = 0.obs;

  RxString aiSummary = ''.obs;

  Map<String, double> projectHours = {};
  Map<String, double> userHours = {};

  Map<String, int> activityCount = {};
  List<String> riskComments = [];

  RxDouble commentQuality = 0.0.obs;

  RxDouble healthScore = 0.0.obs;
  RxBool isLoading = false.obs;

  final aiService = AIService();

  Future<void> uploadCSV() async {
    try {
      isLoading.value = true;
      update();

      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['csv'],
      );

      if (result == null) {
        isLoading.value = false;
        update();
        return;
      }

      final bytes = result.files.single.bytes;

      if (bytes == null) {
        throw Exception("Unable to read file");
      }

      final csvString = utf8.decode(bytes);

      final rows = const CsvToListConverter(
        shouldParseNumbers: false,
        eol: '\n',
      ).convert(csvString);

      print("Total Rows : ${rows.length}");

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
            hours: double.tryParse(row[13].toString()) ?? 0.0,
          ),
        );
      }

      print("Entries Parsed : ${entries.length}");

      calculateData();

      Get.snackbar(
        "Success",
        "Report uploaded successfully",
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.green,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );
    } catch (e) {
      Get.snackbar(
        "Error",
        e.toString(),
        snackPosition: SnackPosition.TOP,
        backgroundColor: Colors.red,
        colorText: Colors.white,
        duration: const Duration(seconds: 3),
      );
    } finally {
      isLoading.value = false;
      update();
    }
  }

  Future<void> calculateData() async {
    totalHours.value = entries.fold(0.0, (sum, item) => sum + item.hours);

    totalProjects.value = entries.map((e) => e.project).toSet().length;

    totalUsers.value = entries.map((e) => e.user).toSet().length;

    // -------------------------
    // Risk Detection
    // -------------------------

    riskComments.clear();
    riskCount.value = 0;

    final riskKeywords = [
      "waiting",
      "pending",
      "blocked",
      "delay",
      "issue",
      "client",
      "review",
      "uat",
      "dependency",
      "approval",
      "hold",
      "error",
      "rejected",
      "clarification",
    ];

    for (var entry in entries) {
      final comment = entry.comment.toLowerCase();

      bool isRisk = riskKeywords.any((keyword) => comment.contains(keyword));

      if (isRisk) {
        riskCount.value++;

        riskComments.add(entry.comment);
      }
    }

    // for (var entry in entries) {
    //   final result = await aiService.analyzeComment(entry.comment);

    //   print(result);
    // }

    // -------------------------
    // Project Hours
    // -------------------------

    projectHours.clear();

    for (var entry in entries) {
      projectHours[entry.project] =
          (projectHours[entry.project] ?? 0) + entry.hours;
    }

    // -------------------------
    // User Hours
    // -------------------------

    userHours.clear();

    for (var entry in entries) {
      userHours[entry.user] = (userHours[entry.user] ?? 0) + entry.hours;
    }

    // -------------------------
    // Activity Distribution
    // -------------------------

    activityCount.clear();

    for (var entry in entries) {
      activityCount[entry.activity] = (activityCount[entry.activity] ?? 0) + 1;
    }

    // -------------------------
    // Comment Quality
    // -------------------------

    int qualityComments = 0;

    final poorComments = [
      "done",
      "completed",
      "fixed",
      "meeting",
      "status update",
      "work",
      "task completed",
    ];

    for (var entry in entries) {
      final comment = entry.comment.trim().toLowerCase();

      bool isGoodComment =
          comment.length > 15 && !poorComments.contains(comment);

      if (isGoodComment) {
        qualityComments++;
      }
    }

    commentQuality.value = entries.isEmpty
        ? 0
        : (qualityComments / entries.length) * 100;

    // -------------------------
    // Health Score
    // -------------------------

    if (entries.isNotEmpty) {
      final riskScore = 100 - ((riskCount.value / entries.length) * 100);

      healthScore.value = ((commentQuality.value * 0.4) + (riskScore * 0.6));

      if (healthScore.value > 100) {
        healthScore.value = 100;
      }
    }

    // -------------------------
    // Top Activities
    // -------------------------

    final topActivities = activityCount.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    String activitySummary = "";

    for (
      int i = 0;
      i < (topActivities.length > 5 ? 5 : topActivities.length);
      i++
    ) {
      activitySummary +=
          "• ${topActivities[i].key} (${topActivities[i].value})\n";
    }

    // -------------------------
    // Top Contributors
    // -------------------------

    final topUsers = userHours.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    String contributorSummary = "";

    for (int i = 0; i < (topUsers.length > 3 ? 3 : topUsers.length); i++) {
      contributorSummary +=
          "• ${topUsers[i].key} "
          "(${topUsers[i].value.toStringAsFixed(1)} hrs)\n";
    }

    // -------------------------
    // Risk Level
    // -------------------------

    String riskLevel = "";

    if (riskCount.value == 0) {
      riskLevel = "Low";
    } else if (riskCount.value <= 5) {
      riskLevel = "Moderate";
    } else if (riskCount.value <= 15) {
      riskLevel = "High";
    } else {
      riskLevel = "Critical";
    }

    // -------------------------
    // Recommendations
    // -------------------------

    List<String> recommendations = [];

    if (riskCount.value > 10) {
      recommendations.add("Review project blockers and dependencies.");
    }

    if (commentQuality.value < 70) {
      recommendations.add("Improve work log descriptions.");
    }

    if (totalHours.value > 160) {
      recommendations.add("Monitor team workload and utilization.");
    }

    if (recommendations.isEmpty) {
      recommendations.add("Project execution appears healthy.");
    }

    String recommendationText = "";

    for (var item in recommendations) {
      recommendationText += "• $item\n";
    }

    // -------------------------
    // AI Summary
    // -------------------------

    aiSummary.value =
        """
Weekly Delivery Summary

Projects Analyzed : ${totalProjects.value}

Resources Active : ${totalUsers.value}

Hours Logged : ${totalHours.value.toStringAsFixed(1)}

Tasks Updated : ${entries.length}

Project Health : ${healthScore.value.toStringAsFixed(0)}%

Comment Quality : ${commentQuality.value.toStringAsFixed(0)}%

Risk Assessment : $riskLevel

Top Activities

$activitySummary

Top Contributors

$contributorSummary

Recommendations

$recommendationText
""";

    update();
  }
}
