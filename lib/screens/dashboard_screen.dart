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
                            ? const Column(
                                children: [
                                  CircularProgressIndicator(
                                    color: Colors.white,
                                  ),
                                  SizedBox(height: 12),
                                  Text(
                                    "Analyzing Report...",
                                    style: TextStyle(color: Colors.white),
                                  ),
                                ],
                              )
                            : ElevatedButton.icon(
                                onPressed: controller.uploadCSV,
                                icon: const Icon(Icons.upload_file),
                                label: const Text("Upload Redmine Report"),
                              ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                GridView.count(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  crossAxisCount: 3,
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
                                    value: e.value / 100,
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
              ],
            ),
          );
        },
      ),
    );
  }
}
