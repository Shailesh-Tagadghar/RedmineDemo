import 'package:flutter/material.dart';

class SummaryCard extends StatelessWidget {

  final String text;

  const SummaryCard({
    super.key,
    required this.text,
  });

  @override
  Widget build(BuildContext context) {

    return Container(
      width: double.infinity,

      decoration: BoxDecoration(
        borderRadius:
            BorderRadius.circular(20),

        gradient:
            const LinearGradient(
          colors: [
            Color(0xff2563EB),
            Color(0xff3B82F6),
          ],
        ),
      ),

      child: Padding(
        padding:
            const EdgeInsets.all(24),

        child: Column(
          crossAxisAlignment:
              CrossAxisAlignment.start,

          children: [

            const Row(
              children: [

                Icon(
                  Icons.auto_awesome,
                  color: Colors.white,
                ),

                SizedBox(width: 10),

                Text(
                  "AI Executive Summary",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight:
                        FontWeight.bold,
                  ),
                ),
              ],
            ),

            const SizedBox(height: 20),

            Text(
              text,
              style: const TextStyle(
                color: Colors.white,
                height: 1.6,
              ),
            ),
          ],
        ),
      ),
    );
  }
}