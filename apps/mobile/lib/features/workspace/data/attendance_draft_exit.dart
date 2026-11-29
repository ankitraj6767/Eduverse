enum AttendanceDraftBackAction { leave, returnToSelections, confirmDiscard }

/// Only a proven idle editor may offer to retain/discard unsent selections.
/// An in-flight write, exception, or pending receipt never takes this path.
AttendanceDraftBackAction attendanceDraftBackAction({
  required bool activeUnsentEditor,
  required bool fromPreview,
  required bool discardPromptOpen,
  required int selectedCount,
}) {
  if (!activeUnsentEditor) return AttendanceDraftBackAction.leave;
  if (fromPreview || discardPromptOpen) {
    return AttendanceDraftBackAction.returnToSelections;
  }
  return selectedCount > 0
      ? AttendanceDraftBackAction.confirmDiscard
      : AttendanceDraftBackAction.leave;
}
