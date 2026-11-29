/// Accept a family shortcut only while its exact issued page is still active.
bool canUseLinkedChildrenShortcut<T extends Object>({
  required bool mounted,
  required bool requestInFlight,
  required T issuedPage,
  required T? displayedPage,
}) => mounted && !requestInFlight && identical(issuedPage, displayedPage);
