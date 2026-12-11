class DailyTask {
  const DailyTask({required this.id, required this.title, required this.period, required this.type, required this.status, required this.points, this.order = 0, this.description, this.minimumGoalLabel, this.deletedAt, this.options = const [], this.selectedOption, this.reason, this.plannedBy, this.createdByMember = false, this.planCue, this.requiresAdultApproval = false, this.initiative, this.skipReason, this.skipReasonNote, this.supportKind, this.supportSteps = const [], this.completedSupportSteps = const [], this.supportStartedAt, this.supportPostponedUntil, this.supportPostponeCount = 0, this.supportHelpCount = 0});
  final String id, title, period, type, status;
  final int points, order;
  final String? description, minimumGoalLabel, selectedOption, reason, plannedBy, planCue;
  final bool createdByMember, requiresAdultApproval;
  final List<String> options;
  final String? initiative, skipReason, skipReasonNote, supportKind;
  final List<String> supportSteps;
  final List<int> completedSupportSteps;
  final DateTime? supportStartedAt, supportPostponedUntil;
  final int supportPostponeCount, supportHelpCount;
  bool get hasStudySupport => supportKind != null && supportSteps.isNotEmpty;
  final DateTime? deletedAt;
  bool get isDone => status.toLowerCase() == 'done';
  bool get isDeleted => deletedAt != null;

  // A local projection only; the server remains authoritative for points.
  DailyTask withLocalSelection({bool? done, String? option}) => DailyTask(
    id: id, title: title, period: period, type: type,
    status: done == null ? status : (done ? 'done' : 'pending'),
    points: points, order: order, description: description,
    minimumGoalLabel: minimumGoalLabel, deletedAt: deletedAt, options: options,
    selectedOption: option ?? selectedOption, reason: reason, plannedBy: plannedBy,
    createdByMember: createdByMember, planCue: planCue,
    requiresAdultApproval: requiresAdultApproval, initiative: initiative,
    skipReason: skipReason, skipReasonNote: skipReasonNote, supportKind: supportKind,
    supportSteps: supportSteps, completedSupportSteps: completedSupportSteps,
    supportStartedAt: supportStartedAt, supportPostponedUntil: supportPostponedUntil,
    supportPostponeCount: supportPostponeCount, supportHelpCount: supportHelpCount,
  );
  factory DailyTask.fromJson(Map<String, dynamic> json) => DailyTask(
    id: json['id']?.toString() ?? '', title: json['title']?.toString() ?? 'Tarefa',
    period: json['period']?.toString() ?? 'morning', type: json['type']?.toString() ?? 'expected',
    status: json['status']?.toString() ?? 'pending', points: (json['points'] as num?)?.toInt() ?? 0,
    order: (json['order'] as num?)?.toInt() ?? 0,
    description: json['description']?.toString(), minimumGoalLabel: json['minimumGoalLabel']?.toString(),
    options: ((json['options'] as List?) ?? const []).map((e) => e.toString()).toList(),
    selectedOption: json['selectedOption']?.toString(), reason: json['reason']?.toString(),
    plannedBy: json['plannedBy']?.toString(), createdByMember: json['createdByMember'] == true,
    planCue: json['planCue']?.toString(), requiresAdultApproval: json['requiresAdultApproval'] == true,
    initiative: json['initiative']?.toString(),
    skipReason: json['skipReason']?.toString(),
    skipReasonNote: json['skipReasonNote']?.toString(),
    supportKind: json['supportKind']?.toString(),
    supportSteps: ((json['supportSteps'] as List?) ?? const []).map((e) => e.toString()).toList(),
    completedSupportSteps: ((json['completedSupportSteps'] as List?) ?? const []).whereType<num>().map((e) => e.toInt()).toList(),
    supportStartedAt: json['supportStartedAt'] == null ? null : DateTime.tryParse(json['supportStartedAt'].toString()),
    supportPostponedUntil: json['supportPostponedUntil'] == null ? null : DateTime.tryParse(json['supportPostponedUntil'].toString()),
    supportPostponeCount: (json['supportPostponeCount'] as num?)?.toInt() ?? 0,
    supportHelpCount: (json['supportHelpCount'] as num?)?.toInt() ?? 0,
    deletedAt: json['deletedAt'] == null ? null : DateTime.tryParse(json['deletedAt'].toString()),
  );
}

class DailyRoutine {
  const DailyRoutine({required this.id, required this.familyId, required this.date, required this.gameTimerEnabled, required this.gameTimerMinutes, required this.gameTimerExtraMinutes, required this.tasks, this.gameTimerSessionMinutes, this.gameTimerSessionStartedAt, this.gameTimerSessionEndsAt, this.gameTimerSessionRemainingSeconds, this.reaction, this.tomorrowPlanConfirmedAt});
  final String id, familyId, date;
  final bool gameTimerEnabled;
  final int gameTimerMinutes, gameTimerExtraMinutes;
  final int? gameTimerSessionMinutes, gameTimerSessionRemainingSeconds;
  final DateTime? gameTimerSessionStartedAt, gameTimerSessionEndsAt;
  final List<DailyTask> tasks;
  final Map<String, dynamic>? reaction;
  final DateTime? tomorrowPlanConfirmedAt;
  int get availableGameMinutes => (gameTimerMinutes + gameTimerExtraMinutes).clamp(0, 1000000);
  int get doneTasks => tasks.where((t) => !t.isDeleted && t.isDone).length;
  int get totalTasks => tasks.where((t) => !t.isDeleted).length;

  DailyRoutine withTasks(List<DailyTask> value) => DailyRoutine(
    id: id, familyId: familyId, date: date, gameTimerEnabled: gameTimerEnabled,
    gameTimerMinutes: gameTimerMinutes, gameTimerExtraMinutes: gameTimerExtraMinutes,
    tasks: value, gameTimerSessionMinutes: gameTimerSessionMinutes,
    gameTimerSessionStartedAt: gameTimerSessionStartedAt,
    gameTimerSessionEndsAt: gameTimerSessionEndsAt,
    gameTimerSessionRemainingSeconds: gameTimerSessionRemainingSeconds,
    reaction: reaction, tomorrowPlanConfirmedAt: tomorrowPlanConfirmedAt,
  );
  factory DailyRoutine.fromJson(Map<String, dynamic> json) => DailyRoutine(
    id: json['id']?.toString() ?? '', familyId: json['familyId']?.toString() ?? '', date: json['date']?.toString() ?? '',
    gameTimerEnabled: json['gameTimerEnabled'] == true, gameTimerMinutes: (json['gameTimerMinutes'] as num?)?.toInt() ?? 120,
    gameTimerExtraMinutes: (json['gameTimerExtraMinutes'] as num?)?.toInt() ?? 0,
    gameTimerSessionMinutes: (json['gameTimerSessionMinutes'] as num?)?.toInt(),
    gameTimerSessionStartedAt: json['gameTimerSessionStartedAt'] == null ? null : DateTime.tryParse(json['gameTimerSessionStartedAt'].toString()),
    gameTimerSessionEndsAt: json['gameTimerSessionEndsAt'] == null ? null : DateTime.tryParse(json['gameTimerSessionEndsAt'].toString()),
    gameTimerSessionRemainingSeconds: (json['gameTimerSessionRemainingSeconds'] as num?)?.toInt(),
    tasks: ((json['tasks'] as List?) ?? const []).whereType<Map<String, dynamic>>().map(DailyTask.fromJson).toList(),
    reaction: json['reaction'] is Map ? Map<String, dynamic>.from(json['reaction'] as Map) : null,
    tomorrowPlanConfirmedAt: json['tomorrowPlanConfirmedAt'] == null ? null : DateTime.tryParse(json['tomorrowPlanConfirmedAt'].toString()),
  );
}

class AuthSession {
  const AuthSession({required this.token, required this.userId, required this.role, required this.name});
  final String token, userId, role, name;
  bool get isAdult => role.toLowerCase() == 'adult';
  factory AuthSession.fromJson(Map<String, dynamic> json) => AuthSession(
    token: json['token']?.toString() ?? '', userId: json['userId']?.toString() ?? '',
    role: json['role']?.toString() ?? '', name: json['name']?.toString() ?? '',
  );
}
