import 'package:life_log/common/utils/money_input.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:life_log/common/utils/date_utils.dart';
import 'package:life_log/core/errors/app_failure.dart';
import 'package:life_log/features/expense/application/delete_expense_record_entry.dart';
import 'package:life_log/features/expense/application/save_expense_record_entry.dart';
import 'package:life_log/features/expense/domain/entities/expense_record_entry.dart';

enum ExpenseRecordEditorStatus {
  editing,
  submitting,
  saved,
  deleting,
  deleted,
  failure,
}

final class ExpenseRecordEditorState extends Equatable {
  final ExpenseRecordEditorStatus status;
  final DateTime selectedDate;
  final ExpenseRecordEntry? existingEntry;
  final bool existingAlreadyDirty;
  final String amountText;
  final String currency;
  final ExpenseRecordEntryCategory category;
  final String merchant;
  final String projectName;
  final String projectStageName;
  final int? tripWorkLogId;
  final String? tripWorkLogSyncId;
  final String note;
  final AppFailure? failure;

  const ExpenseRecordEditorState({
    required this.status,
    required this.selectedDate,
    required this.existingEntry,
    required this.existingAlreadyDirty,
    required this.amountText,
    required this.currency,
    required this.category,
    required this.merchant,
    required this.projectName,
    required this.projectStageName,
    required this.tripWorkLogId,
    required this.tripWorkLogSyncId,
    required this.note,
    this.failure,
  });

  factory ExpenseRecordEditorState.initial({
    required DateTime selectedDate,
    ExpenseRecordEntry? existingEntry,
    bool existingAlreadyDirty = false,
    String? initialProjectName,
    String? initialProjectStageName,
  }) {
    final entry = existingEntry;
    return ExpenseRecordEditorState(
      status: ExpenseRecordEditorStatus.editing,
      selectedDate: dateOnlyLocal(entry?.expenseDate ?? selectedDate),
      existingEntry: entry,
      existingAlreadyDirty: existingAlreadyDirty,
      amountText: _formatNumber(entry?.amount),
      currency: entry?.currency ?? 'CNY',
      category: entry?.category ?? ExpenseRecordEntryCategory.other,
      merchant: entry?.merchant ?? '',
      projectName: entry?.projectName ?? initialProjectName?.trim() ?? '',
      projectStageName:
          entry?.projectStageName ??
          (entry == null ? initialProjectStageName?.trim() : null) ??
          '',
      tripWorkLogId: entry?.tripWorkLogId,
      tripWorkLogSyncId: entry?.tripWorkLogSyncId,
      note: entry?.note ?? '',
    );
  }

  ExpenseRecordEditorState copyWith({
    ExpenseRecordEditorStatus? status,
    DateTime? selectedDate,
    String? amountText,
    String? currency,
    ExpenseRecordEntryCategory? category,
    String? merchant,
    String? projectName,
    String? projectStageName,
    int? tripWorkLogId,
    String? tripWorkLogSyncId,
    bool clearTripWorkLog = false,
    String? note,
    AppFailure? failure,
    bool clearFailure = false,
  }) {
    return ExpenseRecordEditorState(
      status: status ?? this.status,
      selectedDate: selectedDate ?? this.selectedDate,
      existingEntry: existingEntry,
      existingAlreadyDirty: existingAlreadyDirty,
      amountText: amountText ?? this.amountText,
      currency: currency ?? this.currency,
      category: category ?? this.category,
      merchant: merchant ?? this.merchant,
      projectName: projectName ?? this.projectName,
      projectStageName: projectStageName ?? this.projectStageName,
      tripWorkLogId: clearTripWorkLog
          ? null
          : tripWorkLogId ?? this.tripWorkLogId,
      tripWorkLogSyncId: clearTripWorkLog
          ? null
          : tripWorkLogSyncId ?? this.tripWorkLogSyncId,
      note: note ?? this.note,
      failure: clearFailure ? null : failure ?? this.failure,
    );
  }

  @override
  List<Object?> get props => [
    status,
    selectedDate,
    existingEntry,
    existingAlreadyDirty,
    amountText,
    currency,
    category,
    merchant,
    projectName,
    projectStageName,
    tripWorkLogId,
    tripWorkLogSyncId,
    note,
    failure,
  ];
}

final class ExpenseRecordEditorCubit extends Cubit<ExpenseRecordEditorState> {
  int? _linkedId;
  String? _linkedSync, _linkedName;
  void bindProject(String name, int? id, String? sync) {
    _linkedName = name.trim();
    _linkedId = id;
    _linkedSync = sync;
  }

  final SaveExpenseRecordEntry _saveEntry;
  final DeleteExpenseRecordEntry _deleteEntry;

  ExpenseRecordEditorCubit({
    required SaveExpenseRecordEntry saveEntry,
    required DeleteExpenseRecordEntry deleteEntry,
    required DateTime selectedDate,
    ExpenseRecordEntry? existingEntry,
    bool existingAlreadyDirty = false,
    String? initialProjectName,
    String? initialProjectStageName,
  }) : _saveEntry = saveEntry,
       _deleteEntry = deleteEntry,
       super(
         ExpenseRecordEditorState.initial(
           selectedDate: selectedDate,
           existingEntry: existingEntry,
           existingAlreadyDirty: existingAlreadyDirty,
           initialProjectName: initialProjectName,
           initialProjectStageName: initialProjectStageName,
         ),
       );

  void changeDate(DateTime selectedDate) {
    if (isClosed || _busy) return;
    emit(_editingState(selectedDate: dateOnlyLocal(selectedDate)));
  }

  void changeAmountText(String amountText) {
    if (isClosed || _busy) return;
    emit(_editingState(amountText: amountText));
  }

  void changeCurrency(String currency) {
    if (isClosed || _busy) return;
    emit(
      state.copyWith(
        status: ExpenseRecordEditorStatus.editing,
        currency: currency,
        clearFailure: true,
      ),
    );
  }

  bool get _busy =>
      state.status == ExpenseRecordEditorStatus.submitting ||
      state.status == ExpenseRecordEditorStatus.deleting;

  void changeCategory(ExpenseRecordEntryCategory category) {
    if (isClosed || _busy) return;
    emit(_editingState(category: category));
  }

  void changeMerchant(String merchant) {
    if (isClosed || _busy) return;
    emit(_editingState(merchant: merchant));
  }

  void changeProjectName(String projectName) {
    if (isClosed || _busy) return;
    final nextProjectName = projectName.trim();
    emit(
      _editingState(
        projectName: projectName,
        projectStageName: nextProjectName == state.projectName.trim()
            ? state.projectStageName
            : '',
        clearTripWorkLog: nextProjectName != state.projectName.trim(),
      ),
    );
  }

  void changeProjectStageName(String projectStageName) {
    if (isClosed || _busy) return;
    emit(_editingState(projectStageName: projectStageName.trim()));
  }

  void changeTripWorkLog({int? id, String? syncId}) {
    if (isClosed || _busy) return;
    emit(
      _editingState(
        tripWorkLogId: id,
        tripWorkLogSyncId: syncId,
        clearTripWorkLog: id == null && syncId == null,
      ),
    );
  }

  void changeNote(String note) {
    if (isClosed || _busy) return;
    emit(_editingState(note: note));
  }

  Future<void> submit() async {
    if (isClosed || _busy) return;

    final entry = _entryFromState();
    if (entry == null) return;

    emit(
      state.copyWith(
        status: ExpenseRecordEditorStatus.submitting,
        clearFailure: true,
      ),
    );
    final result = await _saveEntry(entry, markDirty: _shouldMarkDirty(entry));
    if (isClosed) return;
    result.when(
      success: (_) =>
          emit(state.copyWith(status: ExpenseRecordEditorStatus.saved)),
      failure: (failure) => emit(
        state.copyWith(
          status: ExpenseRecordEditorStatus.failure,
          failure: failure,
        ),
      ),
    );
  }

  Future<void> delete() async {
    if (isClosed || _busy) return;

    final existing = state.existingEntry;
    if (existing == null) {
      emit(
        state.copyWith(
          status: ExpenseRecordEditorStatus.failure,
          failure: const AppFailure(
            code: 'expense-record/editor/delete-missing-entry',
            message: 'Cannot delete an expense record that has not been saved.',
          ),
        ),
      );
      return;
    }

    emit(
      state.copyWith(
        status: ExpenseRecordEditorStatus.deleting,
        clearFailure: true,
      ),
    );
    final result = await _deleteEntry(existing.id);
    if (isClosed) return;
    result.when(
      success: (_) =>
          emit(state.copyWith(status: ExpenseRecordEditorStatus.deleted)),
      failure: (failure) => emit(
        state.copyWith(
          status: ExpenseRecordEditorStatus.failure,
          failure: failure,
        ),
      ),
    );
  }

  ExpenseRecordEditorState _editingState({
    DateTime? selectedDate,
    String? amountText,
    ExpenseRecordEntryCategory? category,
    String? merchant,
    String? projectName,
    String? projectStageName,
    int? tripWorkLogId,
    String? tripWorkLogSyncId,
    bool clearTripWorkLog = false,
    String? note,
  }) {
    return state.copyWith(
      status: ExpenseRecordEditorStatus.editing,
      selectedDate: selectedDate,
      amountText: amountText,
      category: category,
      merchant: merchant,
      projectName: projectName,
      projectStageName: projectStageName,
      tripWorkLogId: tripWorkLogId,
      tripWorkLogSyncId: tripWorkLogSyncId,
      clearTripWorkLog: clearTripWorkLog,
      note: note,
      clearFailure: true,
    );
  }

  ExpenseRecordEntry? _entryFromState() {
    final amount = double.tryParse(state.amountText.trim());
    final unchangedAmount =
        state.existingEntry != null &&
        amount != null &&
        amount.isFinite &&
        amount >= 0 &&
        amount == state.existingEntry!.amount &&
        state.currency == state.existingEntry!.currency;
    final amountError = unchangedAmount
        ? null
        : moneyInputError(state.amountText, state.currency);
    if (amountError != null || amount == null) {
      emit(
        state.copyWith(
          status: ExpenseRecordEditorStatus.failure,
          failure: AppFailure(
            code: 'expense-record/editor/invalid-amount',
            message: amountError ?? '请输入有效金额',
          ),
        ),
      );
      return null;
    }

    final projectName = _emptyToNull(state.projectName);
    final hasProject = projectName != null;
    final isSameProject =
        hasProject &&
        _normalizeText(state.existingEntry?.projectName) == projectName;

    return ExpenseRecordEntry(
      id: state.existingEntry?.id ?? 0,
      createdAt: state.existingEntry?.createdAt,
      updatedAt: state.existingEntry?.updatedAt,
      expenseDate: state.selectedDate,
      amount: amount,
      currency: state.currency,
      category: state.category,
      merchant: _emptyToNull(state.merchant),
      projectId: isSameProject
          ? state.existingEntry?.projectId
          : projectName == _linkedName
          ? _linkedId
          : null,
      projectSyncId: isSameProject
          ? state.existingEntry?.projectSyncId
          : projectName == _linkedName
          ? _linkedSync
          : null,
      projectName: projectName,
      projectStageName: hasProject
          ? _emptyToNull(state.projectStageName)
          : null,
      tripWorkLogId: state.tripWorkLogId,
      tripWorkLogSyncId: _emptyToNull(state.tripWorkLogSyncId ?? ''),
      note: _emptyToNull(state.note),
    );
  }

  bool _shouldMarkDirty(ExpenseRecordEntry entry) {
    final existing = state.existingEntry;
    if (existing == null || state.existingAlreadyDirty) {
      return true;
    }
    return _hasBusinessChanges(entry, existing);
  }

  bool _hasBusinessChanges(
    ExpenseRecordEntry next,
    ExpenseRecordEntry previous,
  ) {
    return dateOnlyLocal(next.expenseDate) !=
            dateOnlyLocal(previous.expenseDate) ||
        next.amount != previous.amount ||
        next.currency != previous.currency ||
        next.category != previous.category ||
        _normalizeText(next.merchant) != _normalizeText(previous.merchant) ||
        _normalizeText(next.note) != _normalizeText(previous.note) ||
        next.projectId != previous.projectId ||
        _normalizeText(next.projectSyncId) !=
            _normalizeText(previous.projectSyncId) ||
        _normalizeText(next.projectName) !=
            _normalizeText(previous.projectName) ||
        _normalizeText(next.projectStageName) !=
            _normalizeText(previous.projectStageName) ||
        next.tripWorkLogId != previous.tripWorkLogId ||
        _normalizeText(next.tripWorkLogSyncId) !=
            _normalizeText(previous.tripWorkLogSyncId);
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

String _normalizeText(String? value) => value?.trim() ?? '';
