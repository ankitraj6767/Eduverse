part of 'workspace_screen.dart';

enum _AssetScreen {
  categories,
  items,
  detail,
  history,
  outOfService,
  retirement,
}

class _SchoolAssetsView extends StatefulWidget {
  const _SchoolAssetsView({
    required this.school,
    required this.runtime,
    super.key,
  });
  final SchoolMembership school;
  final WorkspaceRuntime runtime;

  @override
  State<_SchoolAssetsView> createState() => _SchoolAssetsViewState();
}

class _SchoolAssetsViewState extends State<_SchoolAssetsView> {
  _AssetScreen _screen = _AssetScreen.categories;
  SchoolAssetCategory? _category;
  SchoolAssetRecord? _selected;
  final _outOfService = GlobalKey<_AssetOutOfServiceConfirmState>();
  final _attempts = <AssetOutOfServiceFence>[];

  bool _back() {
    if (_screen == _AssetScreen.categories) return false;
    if ((_screen == _AssetScreen.outOfService ||
            _screen == _AssetScreen.retirement) &&
        (_outOfService.currentState?._warnBeforeLeaving() ?? false)) {
      return true;
    }
    setState(() {
      switch (_screen) {
        case _AssetScreen.categories:
          break;
        case _AssetScreen.items:
          _category = null;
          _screen = _AssetScreen.categories;
        case _AssetScreen.detail:
          _selected = null;
          _screen = _AssetScreen.items;
        case _AssetScreen.history:
        case _AssetScreen.outOfService:
        case _AssetScreen.retirement:
          _screen = _AssetScreen.detail;
      }
    });
    return true;
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey(_screen),
    child: switch (_screen) {
      _AssetScreen.categories => _categories(),
      _AssetScreen.items => _items(_category!),
      _AssetScreen.detail => _detail(_selected!),
      _AssetScreen.history => _history(_selected!),
      _AssetScreen.outOfService => _reviewOutOfService(_selected!),
      _AssetScreen.retirement => _reviewOutOfService(_selected!, retire: true),
    },
  );

  Widget _categories() =>
      _WorkspacePager<AssetBrowsePage<SchoolAssetCategory>, AssetBrowseCursor>(
        load: (after, cancel) => widget.runtime.directory.schoolAssetCategories(
          widget.school,
          after: after,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Asset categories could not be loaded',
        content: (data, page, first, next) => _browse(
          title: 'Fixed assets',
          subtitle: widget.school.displayName,
          refresh: 'Refresh asset categories',
          empty: page == 1
              ? 'No fixed asset categories are recorded.'
              : 'No more asset categories were found.',
          data: data,
          page: page,
          first: first,
          next: next,
          tile: (category) => Card(
            child: ListTile(
              title: Text(category.label),
              subtitle: Text(
                '${category.code} · ${category.enabled ? 'Registration enabled' : 'Registration disabled'}',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _category = category;
                _screen = _AssetScreen.items;
              }),
            ),
          ),
        ),
      );

  Widget _items(SchoolAssetCategory category) =>
      _WorkspacePager<AssetBrowsePage<SchoolAssetRecord>, AssetBrowseCursor>(
        load: (after, cancel) => widget.runtime.directory.schoolAssets(
          widget.school,
          category,
          after: after,
          cancel: cancel,
        ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'Assets could not be loaded',
        content: (data, page, first, next) => _browse(
          title: 'Assets in category',
          subtitle: category.label,
          refresh: 'Refresh assets',
          empty: page == 1
              ? 'No fixed assets are recorded in this category.'
              : 'No more fixed assets were found.',
          data: data,
          page: page,
          first: first,
          next: next,
          tile: (asset) => Card(
            child: ListTile(
              title: Text(asset.label),
              subtitle: Text('${asset.tag} · ${asset.state.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => setState(() {
                _selected = asset;
                _screen = _AssetScreen.detail;
              }),
            ),
          ),
        ),
      );

  Widget _browse<T>({
    required String title,
    required String subtitle,
    required String refresh,
    required String empty,
    required AssetBrowsePage<T> data,
    required int page,
    required VoidCallback first,
    required ValueChanged<AssetBrowseCursor> next,
    required Widget Function(T) tile,
  }) => _List(
    count: data.rows.length + 3,
    item: (_, index) {
      if (index == 0) return _Heading(title, subtitle);
      if (index == 1) {
        return _WorkspacePageStart(page: page, first: first, label: refresh);
      }
      if (index == data.rows.length + 2) {
        return _WorkspacePageEnd(
          page: page,
          empty: data.rows.isEmpty ? empty : null,
          onNext: data.next == null ? null : () => next(data.next!),
        );
      }
      return tile(data.rows[index - 2]);
    },
  );

  Widget _detail(
    SchoolAssetRecord selected,
  ) => _WorkspacePager<SchoolAssetRecord, Never>(
    load: (_, cancel) => widget.runtime.directory.schoolAssetRecord(
      widget.school,
      selected,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'The asset could not be loaded',
    content: (asset, page, first, _) {
      final canReview =
          widget.school.canReviewAssetOutOfService &&
          asset.state != SchoolAssetState.retired &&
          !_attempts.any((fence) => fence.matches(asset));
      final canRetire =
          canReview && asset.state == SchoolAssetState.outOfService;
      return _List(
        count: canRetire
            ? 6
            : canReview
            ? 5
            : 4,
        item: (context, index) => switch (index) {
          0 => _Heading(asset.label, widget.school.displayName),
          1 => Text(
            'Asset tag: ${asset.tag}\n'
            'State at last check: ${asset.state.label}\n'
            'Category at registration: ${asset.registeredCategoryLabel}\n'
            'Registered school date: ${MaterialLocalizations.of(context).formatFullDate(asset.registeredOn)}',
          ),
          2 => _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh asset details',
          ),
          3 => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _selected = asset;
                _screen = _AssetScreen.history;
              }),
              child: const Text('View state history'),
            ),
          ),
          5 => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _selected = asset;
                _screen = _AssetScreen.retirement;
              }),
              child: const Text('Review permanent retirement'),
            ),
          ),
          _ => Align(
            alignment: AlignmentDirectional.centerStart,
            child: OutlinedButton(
              onPressed: () => setState(() {
                _selected = asset;
                _screen = _AssetScreen.outOfService;
              }),
              child: Text(
                asset.state == SchoolAssetState.outOfService
                    ? 'Review restoring availability'
                    : 'Review taking this asset out of service',
              ),
            ),
          ),
        },
      );
    },
  );

  Widget _reviewOutOfService(SchoolAssetRecord asset, {bool retire = false}) =>
      _WorkspacePager<AssetOutOfServiceReview, Never>(
        load: (_, cancel) => retire
            ? widget.runtime.directory.reviewAssetRetirement(
                widget.school,
                asset,
                cancel: cancel,
              )
            : asset.state == SchoolAssetState.outOfService
            ? widget.runtime.directory.reviewAssetReturnToService(
                widget.school,
                asset,
                cancel: cancel,
              )
            : widget.runtime.directory.reviewAssetOutOfService(
                widget.school,
                asset,
                cancel: cancel,
              ),
        signOut: widget.runtime.session.signOut,
        errorTitle: 'This asset could not be verified for a state change',
        content: (review, _, _, _) => _AssetOutOfServiceConfirm(
          key: _outOfService,
          school: widget.school,
          runtime: widget.runtime,
          review: review,
          rememberAttempt: (fence) => _attempts.add(fence),
          leave: () => setState(() => _screen = _AssetScreen.detail),
        ),
      );

  Widget _history(
    SchoolAssetRecord selected,
  ) => _WorkspacePager<AssetStateHistoryPage, AssetStateHistoryCursor>(
    load: (after, cancel) => widget.runtime.directory.schoolAssetStateHistory(
      widget.school,
      selected,
      after: after,
      cancel: cancel,
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Asset state history could not be loaded',
    content: (data, page, first, next) => _List(
      count: data.events.length + 4,
      item: (context, index) {
        if (index == 0) {
          return _Heading(
            'Asset state history',
            '${data.asset.label} · ${data.asset.tag}',
          );
        }
        if (index == 1) {
          return const Text(
            'Recorded state changes in revision order, with school calendar dates.',
          );
        }
        if (index == 2) {
          return _WorkspacePageStart(
            page: page,
            first: first,
            label: 'Refresh state history',
          );
        }
        if (index == data.events.length + 3) {
          return _WorkspacePageEnd(
            page: page,
            empty: data.events.isEmpty
                ? (page == 1
                      ? 'No state changes are recorded for this asset.'
                      : 'No more state changes were found.')
                : null,
            onNext: data.next == null ? null : () => next(data.next!),
          );
        }
        final change = data.events[index - 3];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    '${change.before.label} → ${change.after.label}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  MaterialLocalizations.of(
                    context,
                  ).formatFullDate(change.schoolDay),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
