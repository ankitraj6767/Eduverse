/// Only a ready, current ordinary roster uses the general refresh. The
/// correction and reviewed-receipt flows have their own existing actions.
bool ordinaryAttendanceCanRefresh({
  required bool sameSelectedDay,
  required bool current,
  required bool ready,
  required bool hasCorrectionRefresh,
  required bool hasReviewedReceipt,
}) =>
    sameSelectedDay &&
    current &&
    ready &&
    !hasCorrectionRefresh &&
    !hasReviewedReceipt;
