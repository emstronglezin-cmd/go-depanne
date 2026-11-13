class AppNotice {
  const AppNotice({
    required this.title,
    required this.body,
    this.missionId,
  });

  final String title;
  final String body;
  final String? missionId;
}
