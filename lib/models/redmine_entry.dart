class RedmineEntry {
  final String project;
  final String user;
  final String activity;
  final String comment;
  final double hours;

  RedmineEntry({
    required this.project,
    required this.user,
    required this.activity,
    required this.comment,
    required this.hours,
  });
}