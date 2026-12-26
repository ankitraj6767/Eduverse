part of 'workspace_screen.dart';

enum _AssetScreen {
  categories,
  tagLookup,
  items,
  detail,
  history,
  outOfService,
  retirement,
  labelCorrection,
  labelClosed,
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
  SchoolAssetState? _itemState;
  ({AssetBrowseCursor after, int page})? _itemsPosition;
  Object? _visibleItemsPage;
  final _outOfService = GlobalKey<_AssetOutOfServiceConfirmState>();
  final _attempts = <AssetOutOfServiceFence>[];

  final _labelCorrection=GlobalKey<_ReviewedAssetLabelCorrectionViewState>();

  bool _labelMayHaveSent=false;

  void _retireLabelSelection(bool possible){
    _labelMayHaveSent=possible;
    _selected=null;
    _category=null;
    _itemState=null;
    _itemsPosition=null;
    _visibleItemsPage=null;
    _screen=_AssetScreen.labelClosed;
  }

  bool _back() {
    if (_screen == _AssetScreen.categories) return false;
    if(_screen==_AssetScreen.labelCorrection){
      final child=_labelCorrection.currentState;
      final possible=child?._possiblySent??false;
      child?._retire();
      setState(()=>_retireLabelSelection(possible));
      return true;
    }
    if(_screen==_AssetScreen.labelClosed){
      setState(()=>_screen=_AssetScreen.categories);
      return true;
    }
    if ((_screen == _AssetScreen.outOfService ||
            _screen == _AssetScreen.retirement) &&
        (_outOfService.currentState?._warnBeforeLeaving() ?? false)) {
      return true;
    }
    setState(() {
      switch (_screen) {
        case _AssetScreen.categories:
          break;
        case _AssetScreen.tagLookup:
          _screen = _AssetScreen.categories;
        case _AssetScreen.items:
          _category = null;
          _itemState = null;
          _itemsPosition = null;
          _visibleItemsPage = null;
          _screen = _AssetScreen.categories;
        case _AssetScreen.detail:
          _selected = null;
          _screen = _AssetScreen.items;
        case _AssetScreen.history:
        case _AssetScreen.outOfService:
        case _AssetScreen.retirement:
          _screen = _AssetScreen.detail;
        case _AssetScreen.labelCorrection:
        case _AssetScreen.labelClosed:
          break;
      }
    });
    return true;
  }

  @override
  Widget build(BuildContext context) => KeyedSubtree(
    key: ValueKey(_screen),
    child: switch (_screen) {
      _AssetScreen.categories => _categories(),
      _AssetScreen.tagLookup => _SchoolAssetTagLookupView(
        school: widget.school,
        runtime: widget.runtime,
      ),
      _AssetScreen.items => _items(_category!),
      _AssetScreen.detail => _detail(_selected!),
      _AssetScreen.history => _history(_selected!),
      _AssetScreen.outOfService => _reviewOutOfService(_selected!),
      _AssetScreen.retirement => _reviewOutOfService(_selected!, retire: true),
      _AssetScreen.labelCorrection => _labelEditor(_selected!),
      _AssetScreen.labelClosed => _Notice(
        'Fresh asset selection required',_labelMayHaveSent
          ?'A sent label change may have been recorded. Do not send it again; select a fresh record to check.'
          :'Load current asset categories and select a record again.',
        actions:[('Return to fresh assets',()=>setState(()=>_screen=_AssetScreen.categories))]),
    },
  );

  Widget _labelEditor(SchoolAssetRecord selected){
    final school=widget.school,runtime=widget.runtime;
    return _ReviewedAssetLabelCorrectionView(
      key:_labelCorrection,school:school,runtime:runtime,selected:selected,
      onScopeLost:(possible){
        if(mounted&&_screen==_AssetScreen.labelCorrection&&identical(_selected,selected)&&
            identical(widget.school,school)&&identical(widget.runtime,runtime)){
          setState(()=>_retireLabelSelection(possible));
        }
      },
    );
  }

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
          extra: OutlinedButton(
            onPressed: () => setState(() => _screen = _AssetScreen.tagLookup),
            child: const Text('Find an asset by tag'),
          ),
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

  Widget _items(
    SchoolAssetCategory category,
  ) => _WorkspacePager<
    ({
      AssetBrowsePage<SchoolAssetRecord> page,
      AssetBrowseCursor? after,
      Object stamp,
    }),
    AssetBrowseCursor
  >(
    initialPosition: _itemsPosition,
    load: (after, cancel) async => (
      page: await widget.runtime.directory.schoolAssets(
        widget.school,
        category,
        after: after,
        cancel: cancel,
      ),
      after: after,
      stamp: Object(),
    ),
    signOut: widget.runtime.session.signOut,
    errorTitle: 'Assets could not be loaded',
    content: (data, page, first, next) {
      _visibleItemsPage = data.stamp;
      final school = widget.school;
      final runtime = widget.runtime;
      final session = runtime.session;
      final generation = session.generation;
      final epoch = session.protectedReadEpoch;
      bool currentPage() =>
          mounted &&
          _screen == _AssetScreen.items &&
          identical(_category, category) &&
          identical(_visibleItemsPage, data.stamp) &&
          identical(widget.school, school) &&
          identical(widget.runtime, runtime) &&
          school.canReadAssets &&
          session.phase == SessionPhase.signedIn &&
          !session.protectedReadsSuspended &&
          session.generation == generation &&
          session.protectedReadEpoch == epoch;

      final selectedState = _itemState;
      final rows = selectedState == null
          ? data.page.rows
          : data.page.rows
                .where((row) => row.state == selectedState)
                .toList(growable: false);
      final onward = data.page.next;
      return _List(
        count: rows.length + 4,
        item: (_, index) {
          if (index == 0) return _Heading('Assets in category', category.label);
          if (index == 1) {
            return _WorkspacePageStart(
              page: page,
              first: () {
                if (!currentPage()) return;
                _visibleItemsPage = null;
                first();
              },
              label: 'Refresh assets',
            );
          }
          if (index == 2) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Filter this page by state'),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final state in [null, ...SchoolAssetState.values])
                      ChoiceChip(
                        label: Text(state?.label ?? 'All'),
                        selected: _itemState == state,
                        onSelected: (_) {
                          if (!currentPage() || _itemState == state) return;
                          setState(() => _itemState = state);
                        },
                      ),
                  ],
                ),
              ],
            );
          }
          if (index == rows.length + 3) {
            return _WorkspacePageEnd(
              page: page,
              empty: rows.isNotEmpty
                  ? null
                  : selectedState != null
                  ? 'No assets on this page match the selected state.'
                  : page == 1
                  ? 'No fixed assets are recorded in this category.'
                  : 'No more fixed assets were found.',
              onNext: onward == null
                  ? null
                  : () {
                      if (!currentPage()) return;
                      _visibleItemsPage = null;
                      next(onward);
                    },
            );
          }
          final asset = rows[index - 3];
          return Card(
            child: ListTile(
              title: Text(asset.label),
              subtitle: Text('${asset.tag} · ${asset.state.label}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                if (!currentPage() ||
                    (_itemState != null && _itemState != asset.state)) {
                  return;
                }
                final after = data.after;
                setState(() {
                  _itemsPosition = after == null
                      ? null
                      : (after: after, page: page);
                  _visibleItemsPage = null;
                  _selected = asset;
                  _screen = _AssetScreen.detail;
                });
              },
            ),
          );
        },
      );
    },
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
    Widget? extra,
  }) => _List(
    count: data.rows.length + 3 + (extra == null ? 0 : 1),
    item: (_, index) {
      if (index == 0) return _Heading(title, subtitle);
      if (index == 1 && extra != null) {
        return Align(alignment: AlignmentDirectional.centerStart, child: extra);
      }
      final rowIndex = extra == null ? index : index - 1;
      if (rowIndex == 1) {
        return _WorkspacePageStart(page: page, first: first, label: refresh);
      }
      if (rowIndex == data.rows.length + 2) {
        return _WorkspacePageEnd(
          page: page,
          empty: data.rows.isEmpty ? empty : null,
          onNext: data.next == null ? null : () => next(data.next!),
        );
      }
      return tile(data.rows[rowIndex - 2]);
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
      final school=widget.school,runtime=widget.runtime;
      final canLabel=runtime.directory.canReviewAssetLabelCorrection(school,asset)&&
          !_attempts.any((fence)=>fence.matches(asset));
      final baseCount=canRetire?6:canReview?5:4;
      return _List(
        count: baseCount+(canLabel?1:0),
        item: (context, index) => switch (index) {
          _ when canLabel&&index==baseCount => Align(
            alignment:AlignmentDirectional.centerStart,
            child:OutlinedButton(
              onPressed:(){
                if(!mounted||_screen!=_AssetScreen.detail||!identical(_selected,selected)||
                    !identical(widget.school,school)||!identical(widget.runtime,runtime)||
                    !runtime.directory.canReviewAssetLabelCorrection(school,asset)||
                    _attempts.any((fence)=>fence.matches(asset))){return;}
                setState((){_selected=asset;_screen=_AssetScreen.labelCorrection;});
              },
              child:const Text('Review asset label correction'),
            ),
          ),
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
