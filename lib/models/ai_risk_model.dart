class AiRiskModel {
  final bool risk;
  final String severity;
  final String category;
  final String reason;

  AiRiskModel({
    required this.risk,
    required this.severity,
    required this.category,
    required this.reason,
  });

  factory AiRiskModel.fromJson(Map<String, dynamic> json) {
    return AiRiskModel(
      risk: json["risk"],
      severity: json["severity"],
      category: json["category"],
      reason: json["reason"],
    );
  }
}