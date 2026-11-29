/// Copy for the already verified own-event view. Compare school civil dates
/// from the same snapshot; do not infer seat permission or read device time.
String ownEventIntakeStatus({
  required bool enabled,
  required bool accepting,
  required bool seatAvailable,
  required DateTime schoolToday,
  required DateTime? opensOn,
  required DateTime? closesOn,
}) {
  if (!enabled) return 'New registrations are not enabled.';
  if (accepting) {
    return seatAvailable
        ? 'A seat may be available.'
        : 'No seat is currently available.';
  }
  if (opensOn != null && closesOn != null && !closesOn.isBefore(opensOn)) {
    if (schoolToday.isBefore(opensOn)) {
      return 'Registration has not opened yet.';
    }
    if (schoolToday.isAfter(closesOn)) {
      return 'The registration window has closed.';
    }
  }
  return 'Registration intake is not currently open.';
}
