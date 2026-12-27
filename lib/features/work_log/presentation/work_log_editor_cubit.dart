import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:life_log/common/utils/date_utils.dart';
import 'package:life_log/core/errors/app_failure.dart';
import 'package:life_log/features/project/domain/entities/project_entry.dart';
import 'package:life_log/features/work_log/application/delete_work_log_entry.dart';
import 'package:life_log/features/work_log/application/save_work_log_entry.dart';
import 'package:life_log/features/work_log/domain/entities/work_log_entry.dart';

enum WorkLogEditorStatus {
  editing,
  submitting,
  saved,
  deleting,
  deleted,
  failure,
}

final class WorkLogEditorState extends Equatable {
  final WorkLogEditorStatus status;
  final DateTime selectedDate;
  final List<WorkLogEntry> dayEntries;
  final WorkLogEntry? existingEntry;
  final bool existingAlreadyDirty;
  final WorkLogEntryType type;
  final double overtimeHours;
  final String note;
  final String tripLocation;
  final String transport;
  final String expenseText;
  final bool isReimbursed;
  final int? projectId;
  final String? projectSyncId;
  final String projectName;
  final String projectStageName;
  final String leaveType;
  final String customLeave;
  final AppFailure? failure;

  const WorkLogEditorState({
    required this.status,
    required this.selectedDate,
    required this.dayEntries,
    required this.existingEntry,
    required this.existingAlreadyDirty,
    required this.type,
    required this.overtimeHours,
    required this.note,
    required this.tripLocation,
    required this.transport,
    required this.expenseText,
    required this.isReimbursed,
    required this.projectId,
    required this.projectSyncId,
    required this.projectName,
    required this.projectStageName,
    required this.leaveType,
    required this.customLeave,
    this.failure,
  });

  factory WorkLogEditorState.initial({
    required DateTime selectedDate,
    WorkLogEntry? existingEntry,
    WorkLogEntryType? initialType,
    ProjectEntry? initialProject,
    String? initialProjectStageName,
    bool existingAlreadyDirty = false,
    List<WorkLogEntry> dayEntries = const <WorkLogEntry>[],
  }) {
    final entry = existingEntry;
    final type = entry?.type ?? initialType ?? WorkLogEntryType.work;
    final canLink =
        type == WorkLogEntryType.work || type == WorkLogEntryType.businessTrip;
    final project = entry == null && canLink ? initialProject : null;
    var leaveType = '年假';
    var customLeave = '';

    if (entry?.type == WorkLogEntryType.leave) {
      final location = entry?.location;
      if (location == '年假' ||
          location == '事假' ||
          location == '病假' ||
          location == '调休') {
        leaveType = location!;
      } else {
        leaveType = '其他';
        customLeave = location ?? '';
      }
    }

    return WorkLogEditorState(
      status: WorkLogEditorStatus.editing,
      selectedDate: dateOnlyLocal(entry?.date ?? selectedDate),
      dayEntries: List<WorkLogEntry>.unmodifiable(dayEntries),
      existingEntry: entry,
      existingAlreadyDirty: existingAlreadyDirty,
      type: type,
      overtimeHours: entry?.type == WorkLogEntryType.work
          ? entry?.overtimeHours ?? 0
          : 0,
      note: entry?.note ?? '',
      tripLocation: entry?.type == WorkLogEntryType.businessTrip
          ? entry?.location ?? ''
          : '',
      transport: entry?.type == WorkLogEntryType.businessTrip
          ? entry?.transport ?? '高铁'
          : '高铁',
      expenseText: entry?.type == WorkLogEntryType.businessTrip
          ? _formatNumber(entry?.expenses)
          : '',
      isReimbursed: entry?.type == WorkLogEntryType.businessTrip
          ? entry?.isReimbursed ?? false
          : false,
      projectId: entry != null && canLink ? entry.projectId : project?.id,
      projectSyncId: entry != null && canLink
          ? entry.projectSyncId
          : project?.syncId,
      projectName: entry != null && canLink
          ? entry.projectName ?? ''
          : project?.name.trim() ?? '',
      projectStageName: entry != null && canLink
          ? entry.projectStageName ?? ''
          : project != null
          ? initialProjectStageName?.trim() ?? ''
          : '',
      leaveType: leaveType,
      customLeave: customLeave,
    );
  }

  WorkLogEditorState copyWith({
    WorkLogEditorStatus? status,
    DateTime? selectedDate,
    List<WorkLogEntry>? dayEntries,
    WorkLogEntryType? type,
    double? overtimeHours,
    String? note,
    String? tripLocation,
    String? transport,
    String? expenseText,
    bool? isReimbursed,
    int? projectId,
    String? projectSyncId,
    String? projectName,
    String? projectStageName,
    bool clearProject = false,
    String? leaveType,
    String? customLeave,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return WorkLogEditorState(
      status: status ?? this.status,
      selectedDate: selectedDate == null
          ? this.selectedDate
          : dateOnlyLocal(selectedDate),
      dayEntries: dayEntries == null
          ? this.dayEntries
          : List<WorkLogEntry>.unmodifiable(dayEntries),
      existingEntry: existingEntry,
      existingAlreadyDirty: existingAlreadyDirty,
      type: type ?? this.type,
      overtimeHours: overtimeHours ?? this.overtimeHours,
      note: note ?? this.note,
      tripLocation: tripLocation ?? this.tripLocation,
      transport: transport ?? this.transport,
      expenseText: expenseText ?? this.expenseText,
      isReimbursed: isReimbursed ?? this.isReimbursed,
      projectId: clearProject ? null : projectId ?? this.projectId,
      projectSyncId: clearProject ? null : projectSyncId ?? this.projectSyncId,
      projectName: clearProject ? '' : projectName ?? this.projectName,
      projectStageName: clearProject
          ? ''
          : projectStageName ?? this.projectStageName,
      leaveType: leaveType ?? this.leaveType,
      customLeave: customLeave ?? this.customLeave,
      failure: clearFailure ? null : failure ?? this.failure,
    );
  }

  @override
  List<Object?> get props => [
    status,
    selectedDate,
    dayEntries,
    existingEntry,
    existingAlreadyDirty,
    type,
    overtimeHours,
    note,
    tripLocation,
    transport,
    expenseText,
    isReimbursed,
    projectId,
    projectSyncId,
    projectName,
    projectStageName,
    leaveType,
    customLeave,
    failure,
  ];

  List<WorkLogEntry> get otherSameDayEntries {
    final existingId = existingEntry?.id;
    return dayEntries
        .where((entry) {
          if (dateOnlyLocal(entry.date) != selectedDate) return false;
          if (existingEntry != null && entry.id == existingId) return false;
          return true;
        })
        .toList(growable: false);
  }

  List<WorkLogEntryType> get conflictingTypes {
    return otherSameDayEntries
        .map((entry) => entry.type)
        .where((entryType) => entryType != type)
        .toSet()
        .toList(growable: false);
  }

  bool get hasStatusConflict {
    if (conflictingTypes.isEmpty) return false;
    final original = existingEntry;
    return original == null ||
        dateOnlyLocal(original.date) != selectedDate ||
        type != original.type;
  }

  bool get hasLegacyMultipleStatuses {
    final original = existingEntry;
    return original != null &&
        dateOnlyLocal(original.date) == selectedDate &&
        type == original.type &&
        otherSameDayEntries.any((entry) => entry.type != type);
  }
}

final class WorkLogEditorCubit extends Cubit<WorkLogEditorState> {
  final SaveWorkLogEntry _saveEntry;
  final DeleteWorkLogEntry _deleteEntry;

  bool get _locked =>
      isClosed ||
      state.status == WorkLogEditorStatus.submitting ||
      state.status == WorkLogEditorStatus.deleting ||
      state.status == WorkLogEditorStatus.saved ||
      state.status == WorkLogEditorStatus.deleted;

  WorkLogEditorCubit({
    required SaveWorkLogEntry saveEntry,
    required DeleteWorkLogEntry deleteEntry,
    required DateTime selectedDate,
    WorkLogEntry? existingEntry,
    WorkLogEntryType? initialType,
    ProjectEntry? initialProject,
    String? initialProjectStageName,
    bool existingAlreadyDirty = false,
    List<WorkLogEntry> dayEntries = const <WorkLogEntry>[],
  }) : _saveEntry = saveEntry,
       _deleteEntry = deleteEntry,
       super(
         WorkLogEditorState.initial(
           selectedDate: selectedDate,
           existingEntry: existingEntry,
           initialType: initialType,
           initialProject: initialProject,
           initialProjectStageName: initialProjectStageName,
           existingAlreadyDirty: existingAlreadyDirty,
           dayEntries: dayEntries,
         ),
       );

  void changeDate(DateTime selectedDate, {List<WorkLogEntry>? dayEntries}) {
    emit(_editingState(selectedDate: selectedDate, dayEntries: dayEntries));
  }

  void changeType(WorkLogEntryType type) {
    emit(_editingState(type: type, clearProject: type != state.type));
  }

  void changeNote(String note) {
    emit(_editingState(note: note));
  }

  void changeOvertime(double overtimeHours) {
    emit(_editingState(overtimeHours: overtimeHours));
  }

  void changeTripLocation(String location) {
    emit(_editingState(tripLocation: location));
  }

  void changeTransport(String transport) {
    emit(_editingState(transport: transport));
  }

  void changeExpenseText(String expenseText) {
    emit(_editingState(expenseText: expenseText));
  }

  void changeReimbursed(bool isReimbursed) {
    emit(_editingState(isReimbursed: isReimbursed));
  }

  void changeProject({int? id, String? syncId, String? name}) {
    if (_locked) return;
    final trimmedName = name?.trim() ?? '';
    emit(
      state
          .copyWith(clearProject: true)
          .copyWith(
            status: WorkLogEditorStatus.editing,
            projectId: id,
            projectSyncId: syncId,
            projectName: trimmedName,
            clearFailure: true,
          ),
    );
  }

  void changeProjectStageName(String projectStageName) {
    emit(_editingState(projectStageName: projectStageName.trim()));
  }

  void changeLeaveType(String leaveType) {
    emit(_editingState(leaveType: leaveType));
  }

  void changeCustomLeave(String customLeave) {
    emit(_editingState(customLeave: customLeave));
  }

  Future<void> submit() async {
    if (_locked) return;

    if (state.type == WorkLogEntryType.work &&
        state.otherSameDayEntries.any(
          (entry) =>
              entry.type == WorkLogEntryType.work &&
              (entry.projectId != null ||
                  entry.projectSyncId?.isNotEmpty == true ||
                  state.projectSyncId?.isNotEmpty == true ||
                  entry.projectName?.isNotEmpty == true ||
                  state.projectId != null ||
                  state.projectName.isNotEmpty),
        ) &&
        (state.existingEntry == null ||
            dateOnlyLocal(state.existingEntry!.date) != state.selectedDate)) {
      emit(
        state.copyWith(
          status: WorkLogEditorStatus.failure,
          failure: const AppFailure(
            code: 'work-log/editor/project-conflict',
            message: '当天已有工作记录，请从工时页编辑原记录，避免覆盖项目归属。',
          ),
        ),
      );
      return;
    }
    if (state.hasStatusConflict) {
      emit(
        state.copyWith(
          status: WorkLogEditorStatus.failure,
          failure: AppFailure(
            code: 'work-log/editor/status-conflict',
            message: _statusConflictMessage(),
          ),
        ),
      );
      return;
    }

    final entry = _entryFromState();
    if (entry == null) return;

    emit(
      state.copyWith(
        status: WorkLogEditorStatus.submitting,
        clearFailure: true,
      ),
    );
    final result = await _saveEntry(entry, markDirty: _shouldMarkDirty(entry));
    if (isClosed) return;
    result.when(
      success: (_) => emit(state.copyWith(status: WorkLogEditorStatus.saved)),
      failure: (failure) => emit(
        state.copyWith(status: WorkLogEditorStatus.failure, failure: failure),
      ),
    );
  }

  Future<void> delete() async {
    if (_locked) return;

    final existing = state.existingEntry;
    if (existing == null) {
      emit(
        state.copyWith(
          status: WorkLogEditorStatus.failure,
          failure: const AppFailure(
            code: 'work-log/editor/delete-missing-entry',
            message: 'Cannot delete a work-log entry that has not been saved.',
          ),
        ),
      );
      return;
    }

    emit(
      state.copyWith(status: WorkLogEditorStatus.deleting, clearFailure: true),
    );
    final result = await _deleteEntry(existing.id);
    if (isClosed) return;
    result.when(
      success: (_) => emit(state.copyWith(status: WorkLogEditorStatus.deleted)),
      failure: (failure) => emit(
        state.copyWith(status: WorkLogEditorStatus.failure, failure: failure),
      ),
    );
  }

  WorkLogEditorState _editingState({
    DateTime? selectedDate,
    List<WorkLogEntry>? dayEntries,
    WorkLogEntryType? type,
    double? overtimeHours,
    String? note,
    String? tripLocation,
    String? transport,
    String? expenseText,
    bool? isReimbursed,
    int? projectId,
    String? projectSyncId,
    String? projectName,
    String? projectStageName,
    bool clearProject = false,
    String? leaveType,
    String? customLeave,
  }) {
    if (_locked) return state;
    return state.copyWith(
      status: WorkLogEditorStatus.editing,
      selectedDate: selectedDate,
      dayEntries: dayEntries,
      type: type,
      overtimeHours: overtimeHours,
      note: note,
      tripLocation: tripLocation,
      transport: transport,
      expenseText: expenseText,
      isReimbursed: isReimbursed,
      projectId: projectId,
      projectSyncId: projectSyncId,
      projectName: projectName,
      projectStageName: projectStageName,
      clearProject: clearProject,
      leaveType: leaveType,
      customLeave: customLeave,
      clearFailure: true,
    );
  }

  String _statusConflictMessage() {
    final labels = state.conflictingTypes.map((type) => type.label).join('、');
    if (state.existingEntry == null) {
      return '这一天已有$labels记录，每天只能保留一种状态。请改选相同类型，或先编辑当天已有记录。';
    }
    return '这一天已有$labels记录，不能再改为${state.type.label}。请保留原状态，或先编辑当天其他记录。';
  }

  WorkLogEntry? _entryFromState() {
    double? expenses;
    if (state.type == WorkLogEntryType.businessTrip) {
      final expenseText = state.expenseText.trim();
      if (expenseText.isNotEmpty) {
        expenses = double.tryParse(expenseText);
        if (expenses == null || expenses < 0) {
          emit(
            state.copyWith(
              status: WorkLogEditorStatus.failure,
              failure: const AppFailure(
                code: 'work-log/editor/invalid-expense',
                message: '垫付金额格式不正确',
              ),
            ),
          );
          return null;
        }
      }
    }

    return switch (state.type) {
      WorkLogEntryType.work => WorkLogEntry(
        id: state.existingEntry?.id ?? 0,
        syncId: state.existingEntry?.syncId,
        date: state.selectedDate,
        type: state.type,
        overtimeHours: state.overtimeHours,
        projectId: state.projectId,
        projectSyncId: _emptyToNull(state.projectSyncId ?? ''),
        projectName: _emptyToNull(state.projectName),
        projectStageName: _emptyToNull(state.projectStageName),
        note: state.note,
        createdAt: state.existingEntry?.createdAt,
        updatedAt: state.existingEntry?.updatedAt,
      ),
      WorkLogEntryType.rest => WorkLogEntry(
        id: state.existingEntry?.id ?? 0,
        syncId: state.existingEntry?.syncId,
        date: state.selectedDate,
        type: state.type,
        note: state.note,
        createdAt: state.existingEntry?.createdAt,
        updatedAt: state.existingEntry?.updatedAt,
      ),
      WorkLogEntryType.leave => WorkLogEntry(
        id: state.existingEntry?.id ?? 0,
        syncId: state.existingEntry?.syncId,
        date: state.selectedDate,
        type: state.type,
        location: state.leaveType == '其他'
            ? (state.customLeave.trim().isEmpty
                  ? '请假'
                  : state.customLeave.trim())
            : state.leaveType,
        note: state.note,
        createdAt: state.existingEntry?.createdAt,
        updatedAt: state.existingEntry?.updatedAt,
      ),
      WorkLogEntryType.businessTrip => WorkLogEntry(
        id: state.existingEntry?.id ?? 0,
        syncId: state.existingEntry?.syncId,
        date: state.selectedDate,
        type: state.type,
        location: state.tripLocation,
        transport: state.transport,
        expenses: expenses,
        isReimbursed: state.isReimbursed,
        projectId: state.projectId,
        projectSyncId: _emptyToNull(state.projectSyncId ?? ''),
        projectName: _emptyToNull(state.projectName),
        projectStageName: _emptyToNull(state.projectStageName),
        note: state.note,
        createdAt: state.existingEntry?.createdAt,
        updatedAt: state.existingEntry?.updatedAt,
      ),
    };
  }

  bool _shouldMarkDirty(WorkLogEntry entry) {
    final existing = state.existingEntry;
    if (existing == null || state.existingAlreadyDirty) {
      return true;
    }
    return _hasBusinessChanges(entry, existing);
  }

  bool _hasBusinessChanges(WorkLogEntry next, WorkLogEntry previous) {
    return dateOnlyLocal(next.date) != dateOnlyLocal(previous.date) ||
        next.type != previous.type ||
        next.overtimeHours != previous.overtimeHours ||
        next.location != previous.location ||
        next.transport != previous.transport ||
        next.expenses != previous.expenses ||
        next.projectId != previous.projectId ||
        next.projectSyncId != previous.projectSyncId ||
        next.projectName != previous.projectName ||
        next.projectStageName != previous.projectStageName ||
        next.isReimbursed != previous.isReimbursed ||
        next.note != previous.note;
  }
}

String _formatNumber(double? value) {
  if (value == null) return '';
  return value == value.roundToDouble()
      ? value.toStringAsFixed(0)
      : value.toString();
}

String? _emptyToNull(String value) {
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

extension WorkLogEntryTypePresentation on WorkLogEntryType {
  String get label => switch (this) {
    WorkLogEntryType.work => '工作',
    WorkLogEntryType.businessTrip => '出差',
    WorkLogEntryType.leave => '请假',
    WorkLogEntryType.rest => '休息',
  };
}
