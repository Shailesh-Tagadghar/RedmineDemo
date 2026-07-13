import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../controllers/dashboard_controller.dart';
import '../widgets/kpi_card.dart';
import '../widgets/summary_card.dart';

class DashboardScreen extends StatelessWidget {
  DashboardScreen({super.key});

  final controller = Get.put(DashboardController());

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xffF8FAFC),

      body: GetBuilder<DashboardController>(
        init: controller,
        builder: (_) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(20),

            child: Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    gradient: const LinearGradient(
                      colors: [Color(0xff0F172A), Color(0xff1E293B)],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        "Idealake Insight360",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 28,
                          fontWeight: FontWeight.bold,
                        ),
                      ),

                      const SizedBox(height: 8),

                      const Text(
                        "AI Powered Project Intelligence Dashboard",
                        style: TextStyle(color: Colors.white70),
                      ),

                      const SizedBox(height: 20),

                      Obx(
                        () => controller.isLoading.value
                            ? Column(
                                children: [
                                  const CircularProgressIndicator(
                                    color: Colors.white,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    // Shows batch progress (e.g. "Analyzing
                                    // batch 2 of 5...") while Gemini works
                                    // through the full sheet, instead of a
                                    // static "Analyzing Report..." label.
                                    controller.totalBatches.value > 0
                                        ? "Analyzing batch "
                                              "${controller.currentBatch.value} "
                                              "of ${controller.totalBatches.value}..."
                                        : "Analyzing Report...",
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                ],
                              )
                            : ElevatedButton.icon(
                                onPressed: controller.uploadReport,
                                icon: const Icon(Icons.upload_file),
                                label: const Text(
                                  "Upload Redmine Report (CSV / Excel)",
                                ),
                              ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 4,
                  childAspectRatio: 2,

                  children: [
                    KpiCard(
                      title: "Projects",
                      value: controller.totalProjects.value.toString(),
                    ),

                    KpiCard(
                      title: "Users",
                      value: controller.totalUsers.value.toString(),
                    ),

                    KpiCard(
                      title: "Hours",
                      value: controller.totalHours.value.toStringAsFixed(1),
                    ),

                    KpiCard(
                      title: "Risks",
                      value: controller.riskCount.value.toString(),
                    ),
                    KpiCard(
                      title: "Quality",
                      value:
                          "${controller.commentQuality.value.toStringAsFixed(0)}%",
                    ),

                    KpiCard(
                      title: "Health",
                      value:
                          "${controller.healthScore.value.toStringAsFixed(0)}%",
                    ),

                    KpiCard(
                      title: "AI Score",
                      value:
                          "${controller.healthScore.value.toStringAsFixed(0)}%",
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                SummaryCard(text: controller.aiSummary.value),
                const SizedBox(height: 20),

                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(blurRadius: 10, color: Colors.black12),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "AI Recommendations",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 15),

                        if (controller.recommendations.isEmpty)
                          const Text("No recommendations")
                        else
                          ...controller.recommendations.map(
                            (e) => ListTile(
                              leading: const Icon(
                                Icons.lightbulb,
                                color: Colors.orange,
                              ),
                              title: Text(e),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                Container(
                  width: double.infinity,

                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),

                    boxShadow: [
                      BoxShadow(
                        blurRadius: 10,
                        color: Colors.black.withOpacity(0.05),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Potential Risks",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 10),

                        if (controller.riskComments.isEmpty)
                          const Text("No major risks detected"),

                        ...controller.riskComments
                            .take(5)
                            .map(
                              (risk) => ListTile(
                                leading: const Icon(
                                  Icons.warning_amber_rounded,
                                ),
                                title: Text(risk),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 10,
                        color: Colors.black.withOpacity(0.05),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Project Hours",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 10),

                        ...controller.projectHours.entries.map(
                          (e) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Expanded(flex: 3, child: Text(e.key)),

                                Expanded(
                                  flex: 6,
                                  child: LinearProgressIndicator(
                                    // Was `/ 100`, which overflows/asserts
                                    // once a project logs more than 100
                                    // hours. Scale relative to the busiest
                                    // project instead.
                                    value: e.value / controller.maxProjectHours,
                                  ),
                                ),

                                const SizedBox(width: 10),

                                Text(e.value.toString()),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 10,
                        color: Colors.black.withOpacity(0.05),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Team Utilization",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 15),

                        ...controller.userHours.entries.map(
                          (e) => ListTile(
                            leading: const Icon(Icons.person),
                            title: Text(e.key),
                            trailing: Text("${e.value.toStringAsFixed(1)} hrs"),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 10,
                        color: Colors.black.withOpacity(0.05),
                      ),
                    ],
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          "Activity Distribution",
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),

                        const SizedBox(height: 15),

                        ...controller.activityCount.entries.map((e) {
                          final total = controller.activityCount.values.fold(
                            0,
                            (a, b) => a + b,
                          );

                          final percent = (e.value / total) * 100;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  "${e.key} (${percent.toStringAsFixed(1)}%)",
                                ),

                                const SizedBox(height: 5),

                                LinearProgressIndicator(value: percent / 100),
                              ],
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 40),

                Text(
                  "Powered by Flutter • Groq (Llama 3.3 70B) • GetX",
                  style: TextStyle(color: Colors.grey),
                ),

                const SizedBox(height: 20),
              ],
            ),
          );
        },
      ),
    );
  }
}
