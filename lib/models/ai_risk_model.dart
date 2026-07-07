class AIResponseModel {
  final double healthScore;
  final int riskCount;
  final String riskLevel;
  final String summary;
  final List<String> topRisks;
  final List<String> recommendations;

  AIResponseModel({
    required this.healthScore,
    required this.riskCount,
    required this.riskLevel,
    required this.summary,
    required this.topRisks,
    required this.recommendations,
  });

  factory AIResponseModel.fromJson(Map<String, dynamic> json) {
    return AIResponseModel(
      // Was: (json["healthScore"] as num).toDouble()
      // That throws if Gemini omits the field or returns null for a batch.
      healthScore: (json["healthScore"] as num?)?.toDouble() ?? 0,
      riskCount: (json["riskCount"] as num?)?.toInt() ?? 0,
      riskLevel: (json["riskLevel"] as String?) ?? "Low",
      summary: (json["summary"] as String?) ?? "",
      topRisks: List<String>.from(json["topRisks"] ?? const []),
      recommendations: List<String>.from(json["recommendations"] ?? const []),
    );
  }

  /// Empty/neutral result used as a safe fallback when a batch fails.
  factory AIResponseModel.empty() {
    return AIResponseModel(
      healthScore: 0,
      riskCount: 0,
      riskLevel: "Unknown",
      summary: "",
      topRisks: [],
      recommendations: [],
    );
  }

  /// Combines the per-batch AI results produced while scanning a large CSV
  /// in chunks into a single result for the dashboard.
  static AIResponseModel merge(List<AIResponseModel> batches) {
    final successful = batches.where((b) => b.riskLevel != "Unknown").toList();

    if (successful.isEmpty) {
      return AIResponseModel.empty();
    }

    // Average health score across batches (each batch represents an equal
    // slice of work logs, so a simple mean is a reasonable approximation).
    final avgHealth =
        successful.map((b) => b.healthScore).reduce((a, b) => a + b) /
        successful.length;

    // Risk counts are additive across batches.
    final totalRisk = successful
        .map((b) => b.riskCount)
        .reduce((a, b) => a + b);

    // Risk level severity is the worst (highest) seen across all batches,
    // not an average — one very risky batch should not get diluted.
    const severityOrder = ["Low", "Medium", "High", "Critical"];
    String worstLevel = "Low";
    for (final b in successful) {
      final idx = severityOrder.indexOf(b.riskLevel);
      final worstIdx = severityOrder.indexOf(worstLevel);
      if (idx > worstIdx) worstLevel = b.riskLevel;
    }

    // Merge + dedupe risks/recommendations, cap so the UI stays readable.
    final mergedRisks = <String>{};
    final mergedRecs = <String>{};
    for (final b in successful) {
      mergedRisks.addAll(b.topRisks);
      mergedRecs.addAll(b.recommendations);
    }

    final combinedSummary = successful
        .asMap()
        .entries
        .map((e) => "Batch ${e.key + 1}: ${e.value.summary}")
        .join("\n\n");

    return AIResponseModel(
      healthScore: avgHealth,
      riskCount: totalRisk,
      riskLevel: worstLevel,
      summary: combinedSummary,
      topRisks: mergedRisks.take(8).toList(),
      recommendations: mergedRecs.take(8).toList(),
    );
  }
}
